import SwiftUI

/// A playlist: tick the items you want, choose one quality for all of them.
struct PlaylistPanel: View {
    @Environment(Store.self) private var store
    let info: ProbeResult
    let onQueued: () -> Void

    @AppStorage("mode") private var mode: DownloadMode = .video
    @AppStorage("videoCodec") private var videoCodec: VideoCodec = .auto
    @AppStorage("audioCodec") private var audioCodec: AudioCodec = .auto
    @AppStorage("container") private var container: Container = .mp4
    @AppStorage("audioFormat") private var audioFormat: AudioFormat = .m4a
    @AppStorage("embedThumbnail") private var embedThumbnail = true
    @AppStorage("embedMetadata") private var embedMetadata = true
    @AppStorage("playlistQuality") private var maxQuality = 1080
    @State private var selected: Set<Int> = []

    private var entries: [PlaylistEntry] { info.entries ?? [] }

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            header

            Picker("Download", selection: $mode) {
                Label("Video", systemImage: "film").tag(DownloadMode.video)
                Label("Audio only", systemImage: "waveform").tag(DownloadMode.audio)
            }
            .pickerStyle(.segmented)

            if mode == .video {
                PanelSection("Video") {
                    OptionRow(title: "Quality", icon: "dial.medium", value: "Up to \(maxQuality)p") {
                        Picker("Quality", selection: $maxQuality) {
                            ForEach([4320, 2160, 1440, 1080, 720, 480, 360], id: \.self) { Text("Up to \($0)p").tag($0) }
                        }
                    }
                    ContainerPicker(container: $container)
                    OptionRow(title: "Video codec", icon: "film", value: videoCodec.label) {
                        Picker("Video codec", selection: $videoCodec) {
                            ForEach(VideoCodec.allCases) { Text($0.label).tag($0) }
                        }
                    }
                }
            } else {
                PanelSection("Audio") {
                    OptionRow(title: "Format", icon: "music.note", value: audioFormat.label) {
                        Picker("Format", selection: $audioFormat) {
                            ForEach(AudioFormat.allCases) { Text($0.label).tag($0) }
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                let selectionLayout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                    : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
                selectionLayout {
                    Text("\(selected.count) of \(entries.count) selected")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color.textSecondary)
                        .monospacedDigit()
                    if !typeSize.isAccessibilitySize { Spacer() }
                    Button(selected.count == entries.count ? "Select none" : "Select all") {
                        selected = selected.count == entries.count ? [] : Set(entries.map(\.index))
                    }
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Color.accentText)
                    .frame(minHeight: 44)
                }
                .padding(.horizontal, 16)

                LazyVStack(spacing: 0) {
                    ForEach(entries, id: \.index) { entry in
                        entryRow(entry)
                        if entry.index != entries.last?.index { Hairline(leading: 52) }
                    }
                }
                .card(padding: 0)
            }
        }
        .preference(key: DownloadBarKey.self, value: DownloadBarSpec(
            summary: summary,
            size: nil,
            problem: nil,
            note: nil,
            footnote: nil,
            title: "Download \(selected.count)",
            disabled: selected.isEmpty || store.updating,
            offersContainerFix: false,
            action: queue
        ))
        .onAppear { selected = Set(entries.map(\.index)) }
    }

    private var summary: String {
        mode == .video ? "Up to \(maxQuality)p · \(videoCodec.short) · \(container.label)" : audioFormat.label
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            if let t = info.thumbnail, let u = URL(string: t), !typeSize.isAccessibilitySize {
                AsyncImage(url: u) { $0.resizable().aspectRatio(contentMode: .fill) } placeholder: { Color.bgField }
                    .frame(width: 120, height: 68)
                    .clipShape(.rect(cornerRadius: 10, style: .continuous))
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(info.title ?? "Playlist")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.textPrimary)
                    .lineLimit(3)
                Text("\(entries.count) items" + (info.uploader.map { " · \($0)" } ?? ""))
                    .font(.footnote)
                    .foregroundStyle(Color.textSecondary)
                    .monospacedDigit()
            }
            Spacer(minLength: 0)
        }
        .card(padding: 12)
        .accessibilityElement(children: .combine)
    }

    private func entryRow(_ entry: PlaylistEntry) -> some View {
        let on = selected.contains(entry.index)
        return Button {
            if on { selected.remove(entry.index) } else { selected.insert(entry.index) }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(on ? Color.accentText : Color.textSecondary)
                    .frame(minWidth: 24)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.title ?? "Item \(entry.index)")
                        .font(.subheadline)
                        .foregroundStyle(Color.textPrimary)
                        .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                    if let d = entry.duration {
                        Text(d.durationText).font(.caption).foregroundStyle(Color.textSecondary).monospacedDigit()
                    }
                }
                Spacer(minLength: 0)
            }
            .panelRow()
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func queue() {
        // With "Auto", prefer codecs the chosen container can hold.
        let video = videoCodec != .auto ? videoCodec : container == .mov ? .h264 : container == .webm ? .vp9 : .auto
        let audio = audioCodec != .auto ? audioCodec : container == .mov ? .aac : container == .webm ? .opus : .auto
        // yt-dlp's `res` is the shorter side, so vertical videos are capped the same way.
        let sort = [video.sortKey, "res:\(maxQuality)", audio.sortKey].compactMap { $0 }.joined(separator: ",")
        for entry in entries where selected.contains(entry.index) {
            guard let url = entry.url else { continue }
            var options: [String: Any] = [
                "mode": mode.rawValue,
                "embed_thumbnail": embedThumbnail && !(mode == .video && container == .webm) && !(mode == .audio && audioFormat == .wav),
                "embed_metadata": embedMetadata,
            ]
            let summary: String
            let short: String
            if mode == .video {
                options["format"] = "bv*+ba/b"
                options["container"] = container.rawValue
                options["sort"] = sort
                summary = "Up to \(maxQuality)p · \(videoCodec.short) · \(container.label)"
                short = "Up to \(maxQuality)p \(container.label)"
            } else {
                options["format"] = "ba/b"
                options["audio_format"] = audioFormat.rawValue
                summary = audioFormat.label
                short = audioFormat.rawValue.uppercased()
            }
            store.enqueue(url: url, title: entry.title ?? url, thumbnail: entry.thumbnail ?? info.thumbnail,
                          summary: summary, shortSummary: short, options: options)
        }
        onQueued()
    }
}
