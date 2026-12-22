import SwiftUI

/// A single video: what it is, and exactly what to download.
struct MediaPanel: View {
    @Environment(Store.self) private var store
    let info: ProbeResult
    let url: String
    let onQueued: () -> Void

    @AppStorage("mode") private var mode: DownloadMode = .video
    @AppStorage("videoCodec") private var videoCodec: VideoCodec = .auto
    @AppStorage("audioCodec") private var audioCodec: AudioCodec = .auto
    @AppStorage("container") private var container: Container = .mp4
    @AppStorage("audioFormat") private var audioFormat: AudioFormat = .m4a
    @AppStorage("mp3Quality") private var mp3Quality = "0"
    @AppStorage("embedThumbnail") private var embedThumbnail = true
    @AppStorage("embedMetadata") private var embedMetadata = true
    @AppStorage("sponsorBlock") private var sponsorBlock = false

    /// The quality picked for this video; nil is the best on offer.
    @State private var maxQuality: Int? = nil
    /// The last quality picked by hand, 0 being the best, for the next video.
    @AppStorage("preferredQuality") private var preferredQuality = 0
    @State private var manual = false
    @State private var manualVideo: MediaFormat?
    @State private var manualAudio: MediaFormat?
    @State private var showStreams = false
    @State private var trim = false
    @State private var trimStart = ""
    @State private var trimEnd = ""
    @State private var subtitleLang: String? = nil
    @State private var subtitleAuto = false
    @State private var showAllSubtitles = false

    private var formats: [MediaFormat] { info.formats ?? [] }

    // MARK: selection

    private var pickedVideo: MediaFormat? {
        if manual { return manualVideo }
        return video(upTo: maxQuality)
    }

    private func video(upTo quality: Int?) -> MediaFormat? {
        // With "Auto", pick codecs the chosen container can hold.
        let codec = videoCodec == .auto && container == .mov ? .h264 : videoCodec
        return FormatPicker.bestVideo(formats, maxQuality: quality, codec: codec)
    }

    private var videoModeAudioCodec: AudioCodec {
        guard audioCodec == .auto else { return audioCodec }
        switch container {
        case .mov: return .aac
        case .webm: return .opus
        default: return .auto
        }
    }

    private var pickedAudio: MediaFormat? {
        if manual { return manualAudio }
        if mode == .video, let v = pickedVideo, v.hasAudio { return nil }
        if mode == .audio {
            // Prefer a stream already in the target format, so it's saved without re-encoding.
            let codec: AudioCodec = switch audioFormat {
            case .m4a: .aac
            case .opus: .opus
            default: .auto
            }
            return FormatPicker.bestAudio(formats, codec: codec)
        }
        return FormatPicker.bestAudio(formats, codec: videoModeAudioCodec)
    }

    private var formatSpec: String {
        switch mode {
        case .audio:
            if let a = pickedAudio { return "\(a.format_id)/ba/b" }
            return "ba/b"
        case .video:
            switch (pickedVideo, pickedAudio) {
            case let (v?, a?): return "\(v.format_id)+\(a.format_id)/bv*+ba/b"
            case let (v?, nil):
                if v.hasAudio { return "\(v.format_id)/bv*+ba/b" }
                // "No separate audio" chosen by hand: exactly that, silent.
                return manual ? v.format_id : "\(v.format_id)+ba/\(v.format_id)/b"
            default: return "bv*+ba/b"
            }
        }
    }

    private var estimatedSize: Double? {
        estimate(mode == .audio ? [pickedAudio] : [pickedVideo, pickedAudio])
    }

    private func estimate(_ parts: [MediaFormat?]) -> Double? {
        let sizes = parts.compactMap { $0 }.map(\.size)
        guard !sizes.isEmpty, sizes.allSatisfy({ $0 != nil }) else { return nil }
        var total = sizes.compactMap { $0 }.reduce(0, +)
        if trim, trimProblem == nil, let d = info.duration, d > 0 {
            let s = parseTime(trimStart) ?? 0
            let e = parseTime(trimEnd) ?? d
            total *= max(0, min(e, d) - s) / d
        }
        return total
    }

    /// What will be downloaded, without the size: "1080p60 · AV1 + Opus · MP4".
    private var formatSummary: String {
        var parts: [String] = []
        switch mode {
        case .video:
            if let v = pickedVideo {
                parts.append(v.qualityName + (v.hdrLabel.map { " " + $0 } ?? ""))
                parts.append(v.videoCodecLabel + (pickedAudio.map { " + " + $0.audioCodecLabel } ?? (v.hasAudio ? " + " + v.audioCodecLabel : "")))
            }
            parts.append(container.label)
        case .audio:
            // "Opus 160 kbps → M4A (AAC)"
            let source = pickedAudio.map { $0.audioCodecLabel + ($0.abr.map { " \(Int($0))\u{00A0}kbps" } ?? "") }
            parts.append([source, "→ " + audioFormat.label].compactMap { $0 }.joined(separator: " "))
        }
        if trim, trimProblem == nil { parts.append("Clip") }
        return parts.joined(separator: " · ")
    }

    /// "≈ 81.5 MB", with a no-break space so ≈ never sits alone on a line.
    private var sizeText: String? {
        estimatedSize.map { "≈\u{00A0}\($0.bytesText)" }
    }

    /// Kept with the job, shown in its details.
    private var selectionSummary: String {
        [formatSummary, sizeText].compactMap { $0 }.joined(separator: " · ")
    }

    /// For the finished row: "1080p MP4", "MP3".
    private var shortSummary: String {
        switch mode {
        case .video:
            return [pickedVideo?.qualityName, container.label].compactMap { $0 }.joined(separator: " ")
        case .audio:
            return audioFormat.rawValue.uppercased()
        }
    }

    /// The chosen streams can't go in the chosen container: downloading would fail.
    private var containerProblem: String? {
        guard mode == .video else { return nil }
        let v = pickedVideo, a = pickedAudio ?? (v?.hasAudio == true ? v : nil)
        return container.problem(video: v, audio: a)
    }

    /// Works, but worth knowing.
    private var containerNote: String? {
        guard mode == .video, containerProblem == nil else { return nil }
        switch container {
        case .mp4:
            if let v = pickedVideo, v.videoFamily == .vp9 { return "VP9 in MP4 may not play in Apple's player. VLC or Infuse will play it." }
        case .mkv, .webm:
            return "Apple's player can't open \(container.label). Use VLC or Infuse, or choose MP4."
        case .mov:
            break
        }
        return nil
    }

    /// A merge briefly needs the streams and the finished file side by side.
    private var spaceNote: String? {
        guard let size = estimatedSize,
              let free = try? Store.downloadsFolder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
                  .volumeAvailableCapacityForImportantUsage else { return nil }
        let needed = mode == .video && pickedAudio != nil ? size * 2 : size
        guard free > 0, needed > Double(free) else { return nil }
        return "This needs about \(needed.bytesText) while it downloads. You have \(Double(free).bytesText) free."
    }

    private var coverArtProblem: String? {
        if mode == .video, container == .webm { return "Not supported in WebM" }
        if mode == .audio, audioFormat == .wav { return "Not supported in WAV" }
        return nil
    }

    private var trimProblem: String? {
        guard trim else { return nil }
        let start = trimStart.trimmingCharacters(in: .whitespaces)
        let end = trimEnd.trimmingCharacters(in: .whitespaces)
        if !start.isEmpty, parseTime(start) == nil { return "“From” isn't a time. Use 1:20 or 80." }
        if !end.isEmpty, parseTime(end) == nil { return "“To” isn't a time. Use 1:20 or 80." }
        let s = parseTime(start) ?? 0
        if let e = parseTime(end), e <= s { return "The end has to be after the start." }
        if let d = info.duration, s >= d { return "The video is only \(d.durationText) long." }
        return nil
    }

    // MARK: view

    @Environment(\.dynamicTypeSize) private var typeSize
    #if DEBUG
    // Simulator screenshots only: `-AlembicAdvanced` opens the advanced group.
    @State private var showAdvanced = ProcessInfo.processInfo.arguments.contains("-AlembicAdvanced")
    #else
    @State private var showAdvanced = false
    #endif

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            header
            Picker("Download", selection: $mode) {
                Label("Video", systemImage: "film").tag(DownloadMode.video)
                Label("Audio only", systemImage: "waveform").tag(DownloadMode.audio)
            }
            .pickerStyle(.segmented)

            if formats.isEmpty {
                Text("This site didn't list its formats, so yt-dlp will choose the best one.")
                    .font(.footnote)
                    .foregroundStyle(Color.textSecondary)
                    .padding(.horizontal, 16)
            } else if mode == .video {
                videoOptions
            } else {
                audioOptions
            }

            extras
        }
        .preference(key: DownloadBarKey.self, value: barSpec)
        .sheet(isPresented: $showStreams) {
            StreamPicker(formats: formats, video: $manualVideo, audio: $manualAudio, mode: mode)
        }
        .sheet(isPresented: $showAllSubtitles) {
            SubtitlePicker(manual: info.subtitles ?? [], auto: info.auto_subtitles ?? [],
                           original: info.original_language) { lang, auto in
                subtitleLang = lang
                subtitleAuto = auto
            }
        }
        .onAppear {
            if preferredQuality > 0, let top = FormatPicker.qualities(formats).first, top > preferredQuality {
                maxQuality = preferredQuality
            }
            manualVideo = FormatPicker.bestVideo(formats, maxQuality: maxQuality, codec: videoCodec)
            manualAudio = FormatPicker.bestAudio(formats, codec: audioCodec)
        }
    }

    private var barSpec: DownloadBarSpec {
        DownloadBarSpec(
            summary: formatSummary,
            size: sizeText,
            problem: containerProblem,
            note: spaceNote ?? containerNote,
            footnote: info.is_live == true ? "This is a live stream. Live downloads aren't supported yet." : nil,
            title: "Download",
            disabled: info.is_live == true || containerProblem != nil || trimProblem != nil || store.updating,
            offersContainerFix: containerProblem != nil,
            action: queue
        )
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let thumb = info.thumbnail, let thumbURL = URL(string: thumb) {
                Color.bgField
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .overlay {
                        AsyncImage(url: thumbURL, transaction: Transaction(animation: .smooth)) { phase in
                            if let image = phase.image {
                                image.resizable().aspectRatio(contentMode: .fill)
                            }
                        }
                    }
                    .clipped()
                    .overlay(alignment: .bottomTrailing) {
                        if let d = info.duration {
                            Text(d.durationText)
                                .font(.caption.weight(.semibold)).monospacedDigit()
                                .padding(.horizontal, 7).padding(.vertical, 3)
                                .background(.black.opacity(0.75), in: .rect(cornerRadius: 6, style: .continuous))
                                .foregroundStyle(.white)
                                .padding(10)
                        }
                    }
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(info.title ?? "Untitled")
                    .font(.headline)
                    .foregroundStyle(Color.textPrimary)
                    .lineLimit(typeSize.isAccessibilitySize ? 4 : 2)
                Text([info.uploader, info.siteName].compactMap { $0 }.joined(separator: " · "))
                    .font(.footnote)
                    .foregroundStyle(Color.textSecondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .card(padding: 0)
        .clipShape(.rect(cornerRadius: 20, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityValue(info.duration.map {
            "Length " + Duration.seconds($0).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))
        } ?? "")
    }

    // MARK: quality

    private var qualityChoices: [QualityTiles.Choice] {
        let qualities = FormatPicker.qualities(formats)
        return qualities.compactMap { quality in
            guard let v = video(upTo: quality), v.quality == quality else { return nil }
            let audio = v.hasAudio ? nil : FormatPicker.bestAudio(formats, codec: videoModeAudioCodec)
            return .init(quality: quality, name: v.qualityName, size: estimate([v, audio])?.bytesText)
        }
    }

    private func choose(_ quality: Int) {
        let isBest = quality == qualityChoices.first?.quality
        maxQuality = isBest ? nil : quality
        preferredQuality = isBest ? 0 : quality
    }

    private var advancedSummary: String {
        manual ? "Exact streams" : "\(videoCodec.short) · \(audioCodec == .auto ? "Auto" : audioCodec.label)"
    }

    @ViewBuilder
    private var videoOptions: some View {
        PanelSection(manual ? "Streams" : "Quality") {
            if manual {
                streamsButton(
                    manualVideo.map { "\($0.resolutionLabel) \($0.videoCodecLabel) · \($0.ext ?? "")" } ?? "No video",
                    manualAudio.map { "\($0.audioCodecLabel) \(Int($0.abr ?? 0)) kbps · \($0.ext ?? "")" } ?? "No separate audio")
            } else {
                QualityTiles(choices: qualityChoices, selected: pickedVideo?.quality, choose: choose)
            }
            ContainerPicker(container: $container)
            DisclosureGroup(isExpanded: $showAdvanced) {
                if !manual {
                    OptionRow(title: "Video codec", icon: "film", value: videoCodec.label) {
                        Picker("Video codec", selection: $videoCodec) {
                            ForEach(VideoCodec.allCases) { Text($0.label).tag($0) }
                        }
                    }
                    OptionRow(title: "Audio codec", icon: "waveform", value: audioCodec.label) {
                        Picker("Audio codec", selection: $audioCodec) {
                            ForEach(AudioCodec.allCases) { Text($0.label).tag($0) }
                        }
                    }
                }
                Toggle(isOn: $manual.animation(.smooth)) {
                    RowLabel("Choose exact streams", icon: "list.bullet.indent")
                }
            } label: {
                RowLabel("Codecs and streams", icon: "slider.horizontal.3")
            }
            .disclosureGroupStyle(RowDisclosureStyle(summary: advancedSummary))
        }
    }

    private func streamsButton(_ line1: String, _ line2: String?) -> some View {
        Button { showStreams = true } label: {
            HStack(spacing: 12) {
                if !typeSize.isAccessibilitySize {
                    Image(systemName: "slider.horizontal.3")
                        .foregroundStyle(Color.textSecondary)
                        .frame(width: 24)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(line1).foregroundStyle(Color.textPrimary)
                    if let line2 {
                        Text(line2).font(.footnote).foregroundStyle(Color.textSecondary)
                    }
                }
                .monospacedDigit()
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.textSecondary)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Choose the exact streams to download")
    }

    @ViewBuilder
    private var audioOptions: some View {
        PanelSection("Audio") {
            OptionRow(title: "Format", icon: "music.note", value: audioFormat.label) {
                Picker("Format", selection: $audioFormat) {
                    ForEach(AudioFormat.allCases) { Text($0.label).tag($0) }
                }
            }
            if audioFormat == .mp3 {
                OptionRow(title: "MP3 quality", icon: "dial.medium", value: mp3Quality == "0" ? "Best (VBR V0)" : mp3Quality.replacingOccurrences(of: "K", with: " kbps")) {
                    Picker("MP3 quality", selection: $mp3Quality) {
                        Text("Best (VBR V0)").tag("0")
                        Text("320 kbps").tag("320K")
                        Text("192 kbps").tag("192K")
                        Text("128 kbps").tag("128K")
                    }
                }
            }
            Toggle(isOn: $manual.animation(.smooth)) {
                RowLabel("Choose exact stream", icon: "slider.horizontal.3")
            }
            if manual {
                streamsButton(manualAudio.map { "\($0.audioCodecLabel) \(Int($0.abr ?? 0)) kbps · \($0.ext ?? "")" } ?? "Choose…", nil)
            }
        } footer: {
            if audioFormat == .m4a, let a = pickedAudio, a.audioFamily != .aac {
                Text("No AAC stream here, so the audio is converted to AAC.")
            } else if audioFormat == .opus, let a = pickedAudio, a.audioFamily == .opus {
                Text("Saved exactly as the site sends it, with no re-encoding.")
            }
        }
    }

    @ViewBuilder
    private var extras: some View {
        PanelSection("Options") {
            Toggle(isOn: $trim.animation(.smooth)) {
                RowLabel("Only part of it", icon: "scissors")
            }
            if trim {
                HStack(spacing: 10) {
                    TimeField(title: "From", text: $trimStart, placeholder: "0:00")
                    TimeField(title: "To", text: $trimEnd, placeholder: info.duration?.durationText ?? "end")
                }
                if let problem = trimProblem {
                    Label(problem, systemImage: "exclamationmark.circle")
                        .font(.footnote)
                        .foregroundStyle(Color.statusWarning)
                }
                if let chapters = info.chapters, !chapters.isEmpty {
                    Menu {
                        ForEach(Array(chapters.enumerated()), id: \.offset) { _, c in
                            Button(c.title ?? "Chapter") {
                                trimStart = (c.start ?? 0).durationText
                                trimEnd = (c.end ?? info.duration ?? 0).durationText
                            }
                        }
                    } label: {
                        HStack(spacing: 12) {
                            if !typeSize.isAccessibilitySize {
                                Image(systemName: "list.bullet")
                                    .frame(width: 24)
                            }
                            Text("Pick a chapter")
                            Spacer(minLength: 0)
                        }
                        .foregroundStyle(Color.accentText)
                        .contentShape(.rect)
                    }
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                // Shows off while the format can't hold art; the saved choice is kept.
                Toggle(isOn: Binding(
                    get: { coverArtProblem == nil && embedThumbnail },
                    set: { if coverArtProblem == nil { embedThumbnail = $0 } }
                )) {
                    RowLabel("Cover art", icon: "photo")
                }
                .disabled(coverArtProblem != nil)
                if let coverArtProblem {
                    Text(coverArtProblem)
                        .font(.caption)
                        .foregroundStyle(Color.textSecondary)
                        // Under the title: icon column plus spacing (no icon at accessibility sizes).
                        .padding(.leading, typeSize.isAccessibilitySize ? 0 : 36)
                }
            }
            Toggle(isOn: $embedMetadata) { RowLabel("Title, artist & chapters", icon: "tag") }
            if mode == .video, !(info.subtitles ?? []).isEmpty || !(info.auto_subtitles ?? []).isEmpty {
                OptionRow(title: "Subtitles", icon: "captions.bubble") {
                    Menu {
                        Button("None") { subtitleLang = nil }
                        if let subs = info.subtitles, !subs.isEmpty {
                            Section("Made by the uploader") {
                                ForEach(subs.prefix(12), id: \.self) { lang in
                                    Button(languageName(lang)) { subtitleLang = lang; subtitleAuto = false }
                                }
                            }
                        }
                        let quick = quickAutoLanguages
                        if !quick.isEmpty {
                            Section("Automatic") {
                                ForEach(quick, id: \.self) { lang in
                                    Button(languageName(lang) + (lang == info.original_language ? " (original)" : "")) {
                                        subtitleLang = lang; subtitleAuto = true
                                    }
                                }
                            }
                        }
                        Button("All languages…") { showAllSubtitles = true }
                    } label: {
                        MenuLabel(subtitleLang.map { languageName($0) + (subtitleAuto ? " (auto)" : "") } ?? "None")
                    }
                    .accessibilityLabel("Subtitles")
                }
            }
            if info.isYouTube {
                Toggle(isOn: $sponsorBlock) { RowLabel("Cut out sponsor segments", icon: "forward.end") }
            }
        } footer: {
            if trim {
                Text("Only that part is downloaded. Cuts land on the nearest keyframe.")
            }
        }
    }

    // MARK: actions

    private func queue() {
        var options: [String: Any] = [
            "mode": mode.rawValue,
            "format": formatSpec,
            "embed_thumbnail": embedThumbnail && coverArtProblem == nil,
            "embed_metadata": embedMetadata,
        ]
        if mode == .video {
            options["container"] = container.rawValue
            if let lang = subtitleLang {
                options["subtitles"] = ["langs": [lang], "auto": subtitleAuto]
            }
        } else {
            options["audio_format"] = audioFormat.rawValue
            if audioFormat == .mp3 { options["audio_quality"] = mp3Quality }
        }
        if trim {
            var section: [String: Any] = ["start": parseTime(trimStart) ?? 0]
            if let end = parseTime(trimEnd) { section["end"] = end }
            options["section"] = section
        }
        if sponsorBlock, info.isYouTube { options["sponsorblock"] = ["remove": ["sponsor", "selfpromo", "interaction"]] }

        store.enqueue(url: info.webpage_url ?? url, title: info.title ?? url, thumbnail: info.thumbnail,
                      summary: selectionSummary, shortSummary: shortSummary, options: options)
        onQueued()
    }

    /// The original language and the languages this iPhone uses, first.
    private var quickAutoLanguages: [String] {
        let auto = info.auto_subtitles ?? []
        var wanted: [String] = []
        if let o = info.original_language { wanted.append(o) }
        for id in Locale.preferredLanguages {
            let code = Locale(identifier: id).language.languageCode?.identifier ?? id
            wanted.append(code)
        }
        var seen = Set<String>()
        return wanted.filter { auto.contains($0) && seen.insert($0).inserted }
    }
}

/// Every quality on offer with its download size, side by side, so choosing is a
/// comparison and not a guess. A menu at accessibility text sizes.
struct QualityTiles: View {
    struct Choice: Identifiable, Equatable {
        let quality: Int
        let name: String
        let size: String?
        var id: Int { quality }
    }

    let choices: [Choice]
    let selected: Int?
    let choose: (Int) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize.isAccessibilitySize {
            let binding = Binding(get: { selected ?? 0 }, set: choose)
            OptionRow(title: "Quality", value: choices.first { $0.quality == selected }.map(label) ?? "Best available") {
                Picker("Quality", selection: binding) {
                    ForEach(choices) { Text(label($0)).tag($0.quality) }
                }
            }
        } else {
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(choices) { tile($0) }
                    }
                }
                .scrollIndicators(.hidden)
                .contentMargins(.horizontal, 16, for: .scrollContent)
                .onAppear { if let selected { proxy.scrollTo(selected, anchor: .center) } }
            }
            // Runs to the card's edges, so a cut-off tile shows there are more.
            .padding(.horizontal, -16)
            .padding(.vertical, 2)
            .sensoryFeedback(.selection, trigger: selected)
        }
    }

    private func label(_ c: Choice) -> String {
        [c.name, c.size].compactMap { $0 }.joined(separator: ", ")
    }

    private func tile(_ choice: Choice) -> some View {
        let on = choice.quality == selected
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return Button { if !on { choose(choice.quality) } } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(choice.name)
                    .font(.headline)
                    .foregroundStyle(on ? Color.accentText : Color.textPrimary)
                Text(choice.size ?? "Size unknown")
                    .font(.caption)
                    .foregroundStyle(Color.textSecondary)
            }
            .monospacedDigit()
            .lineLimit(1)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(minWidth: 88, alignment: .leading)
            .background(on ? Color.accentText.opacity(0.1) : Color.bgField, in: shape)
            .overlay { if on { shape.strokeBorder(Color.accentText, lineWidth: 1.5) } }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .id(choice.quality)
        .accessibilityLabel(label(choice))
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

func languageName(_ code: String) -> String {
    let base = code.components(separatedBy: "-").first ?? code
    let name = Locale.current.localizedString(forLanguageCode: base) ?? code
    return code.contains("-") ? "\(name) (\(code))" : name
}

/// Title on the left, the control (a menu picker) on the right; stacked at
/// accessibility sizes so each gets the full width.
struct OptionRow<Content: View>: View {
    let title: String
    var icon: String? = nil
    /// The chosen option, shown at accessibility sizes.
    var value: String? = nil
    @ViewBuilder let content: Content
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 8))
        layout {
            RowLabel(title, icon: icon)
            if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
            if typeSize.isAccessibilitySize, let value {
                // The native menu button clips a value that wraps, so draw the label ourselves.
                Menu {
                    content.pickerStyle(.inline).labelsHidden()
                } label: {
                    MenuLabel(value).multilineTextAlignment(.leading)
                }
                .monospacedDigit()
                .accessibilityLabel(title)
                .accessibilityValue(value)
            } else {
                content
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .tint(.accentText)
                    .monospacedDigit()
            }
        }
    }
}

struct MenuLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        HStack(spacing: 4) {
            Text(text)
            Image(systemName: "chevron.up.chevron.down").font(.caption2)
        }
        .foregroundStyle(Color.accentText)
    }
}

struct TimeField: View {
    let title: String
    @Binding var text: String
    let placeholder: String
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(Color.textSecondary)
            TextField(placeholder, text: $text)
                .keyboardType(.numbersAndPunctuation)
                .monospacedDigit()
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .background(Color.bgField, in: .rect(cornerRadius: 10, style: .continuous))
                .accessibilityLabel(title)
        }
    }
}

/// Every stream yt-dlp found, like `yt-dlp -F`, to pick video and audio separately.
struct StreamPicker: View {
    let formats: [MediaFormat]
    @Binding var video: MediaFormat?
    @Binding var audio: MediaFormat?
    let mode: DownloadMode
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if mode == .video {
                    Section {
                        ForEach(FormatPicker.videoStreams(formats)) { f in
                            StreamRow(format: f, selected: video?.id == f.id) {
                                video = f
                                if f.hasAudio { audio = nil }
                            }
                        }
                    } header: {
                        Text("Video")
                    } footer: {
                        Text("Streams marked “+ audio” already contain sound.")
                    }
                    .surfaceRows()
                }
                Section("Audio") {
                    if mode == .video {
                        StreamRow(title: "No separate audio", detail: video?.hasAudio == true ? "Use the video's own sound" : "Video only, silent",
                                  selected: audio == nil) { audio = nil }
                    }
                    ForEach(FormatPicker.audioStreams(formats)) { f in
                        StreamRow(format: f, selected: audio?.id == f.id) { audio = f }
                    }
                }
                .surfaceRows()
            }
            .scrollContentBackground(.hidden)
            .canvasBackground()
            .navigationTitle("Streams")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.large])
    }
}

/// One stream, read like a media inspector: what it is and its tags on top,
/// the technical line underneath, the size on the right.
struct StreamRow: View {
    var format: MediaFormat? = nil
    var title: String? = nil
    var detail: String? = nil
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: "checkmark")
                    .fontWeight(.semibold)
                    .foregroundStyle(Color.accentText)
                    .opacity(selected ? 1 : 0)
                    .frame(width: 20)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(title ?? primary)
                            .font(.body.weight(.medium))
                            .foregroundStyle(Color.textPrimary)
                        ForEach(tags, id: \.self) { tag in
                            Text(tag)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(Color.textSecondary)
                                .padding(.horizontal, 5).padding(.vertical, 1)
                                .background(Color.bgField, in: .rect(cornerRadius: 4))
                        }
                    }
                    Text(detail ?? secondary)
                        .font(.caption)
                        .foregroundStyle(Color.textSecondary)
                        .monospacedDigit()
                }
                Spacer(minLength: 8)
                if let size = format?.size {
                    Text(size.bytesText)
                        .font(.subheadline)
                        .foregroundStyle(Color.textSecondary)
                        .monospacedDigit()
                }
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// "1080p · AV1" or "Opus · 160 kbps · English"
    private var primary: String {
        guard let f = format else { return "" }
        if f.hasVideo { return "\(f.resolutionLabel) · \(f.videoCodecLabel)" }
        var bits = [f.audioCodecLabel, "\(Int(f.abr ?? f.tbr ?? 0)) kbps"]
        if let lang = f.language { bits.append(languageName(lang)) }
        return bits.joined(separator: " · ")
    }

    private var tags: [String] {
        guard let f = format else { return [] }
        var tags: [String] = []
        if let hdr = f.hdrLabel { tags.append(hdr) }
        if f.hasVideo, f.hasAudio { tags.append("+ audio") }
        if f.isHLS { tags.append("HLS") }
        return tags
    }

    /// "#399 · 1920×804 · mp4 · 1520 kbps · 30 fps"
    private var secondary: String {
        guard let f = format else { return "" }
        var bits = ["#\(f.format_id)", f.ext ?? ""]
        if let w = f.width, let h = f.height, f.hasVideo { bits.insert("\(w)×\(h)", at: 1) }
        if let br = f.bitrate, f.hasVideo { bits.append("\(Int(br)) kbps") }
        if let fps = f.fps, f.hasVideo { bits.append("\(Int(fps.rounded())) fps") }
        if let ch = f.audio_channels, !f.hasVideo, ch != 2 { bits.append("\(ch) ch") }
        if let note = f.format_note, !note.isEmpty, !Self.isResolutionNote(note, f) { bits.append(note) }
        return bits.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// yt-dlp's note is often just "1080p" or "1080p60" again: leave it out.
    private static func isResolutionNote(_ note: String, _ f: MediaFormat) -> Bool {
        note.range(of: #"^\d{3,4}p(\d{2})?( HDR)?$"#, options: .regularExpression) != nil || note == f.resolutionLabel
    }
}

/// MP4 / MKV / WebM / MOV. Segmented beside its title normally; a menu at large text sizes.
struct ContainerPicker: View {
    @Binding var container: Container
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize >= .xxLarge {
            OptionRow(title: "File type", icon: "shippingbox", value: container.label) {
                Picker("File type", selection: $container) {
                    ForEach(Container.allCases) { Text($0.label).tag($0) }
                }
            }
        } else {
            // Beside the title when it fits; underneath it when it doesn't, never truncated.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    RowLabel("File type", icon: "shippingbox")
                    Spacer(minLength: 8)
                    segmented.fixedSize()
                }
                VStack(alignment: .leading, spacing: 8) {
                    RowLabel("File type", icon: "shippingbox")
                    segmented
                }
            }
        }
    }

    private var segmented: some View {
        Picker("File type", selection: $container) {
            ForEach(Container.allCases) { Text($0.label).tag($0) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }
}

/// Every subtitle language, searchable (YouTube offers 150+ automatic translations).
struct SubtitlePicker: View {
    let manual: [String]
    let auto: [String]
    let original: String?
    let onPick: (String, Bool) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""

    private func matches(_ code: String) -> Bool {
        search.isEmpty || languageName(code).localizedCaseInsensitiveContains(search) || code.localizedCaseInsensitiveContains(search)
    }

    private func sorted(_ codes: [String]) -> [String] {
        codes.filter(matches).sorted { languageName($0).localizedCompare(languageName($1)) == .orderedAscending }
    }

    var body: some View {
        NavigationStack {
            List {
                if !sorted(manual).isEmpty {
                    Section("Made by the uploader") {
                        ForEach(sorted(manual), id: \.self) { code in
                            Button(languageName(code)) { onPick(code, false); dismiss() }
                        }
                    }
                    .surfaceRows()
                }
                if !sorted(auto).isEmpty {
                    Section {
                        ForEach(sorted(auto), id: \.self) { code in
                            Button(languageName(code) + (code == original ? " (original)" : "")) { onPick(code, true); dismiss() }
                        }
                    } header: {
                        Text("Automatic")
                    } footer: {
                        Text("Made by YouTube's speech recognition, then machine-translated.")
                    }
                    .surfaceRows()
                }
            }
            .scrollContentBackground(.hidden)
            .canvasBackground()
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Language")
            .navigationTitle("Subtitles")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
    }
}
