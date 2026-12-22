import SwiftUI

/// Downloads in progress and just finished, under the link box.
struct DownloadsSection: View {
    @Environment(Store.self) private var store
    @State private var detail: Job?
    @State private var playing: LibraryItem?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text("Downloads")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.textSecondary)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if store.jobs.contains(where: { $0.status == .interrupted }) {
                    Button("Resume all") { withAnimation { store.resumeInterrupted() } }
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(Color.accentText)
                        .frame(minHeight: 44)
                } else if store.jobs.contains(where: { !$0.isActive }) {
                    Button("Clear finished") { withAnimation { store.clearFinished() } }
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(Color.accentText)
                        .frame(minHeight: 44)
                }
            }
            .padding(.horizontal, 16)
            VStack(spacing: 0) {
                ForEach(store.jobs) { job in
                    JobRow(job: job) { open(job) }
                        .contextMenu { menu(for: job) }
                    if job.id != store.jobs.last?.id { Hairline(leading: 112) }
                }
            }
            .card(padding: 0)
        }
        .sheet(item: $detail) { JobDetail(job: $0) }
        .fullScreenCover(item: $playing) { item in
            PlayerScreen(item: item, canConvert: store.engineState == .ready) {
                try await store.convertToMP4(item.url)
            }
        }
    }

    /// A finished download plays; anything else shows its details.
    private func open(_ job: Job) {
        if job.status == .finished, job.warning == nil, let item = job.files.first.flatMap(LibraryItem.init(file:)) {
            playing = item
        } else {
            detail = job
        }
    }

    @ViewBuilder
    private func menu(for job: Job) -> some View {
        Button { detail = job } label: { Label("Details and log", systemImage: "info.circle") }
        Button { UIPasteboard.general.string = job.url } label: { Label("Copy link", systemImage: "link") }
        if !job.isActive {
            Button { withAnimation { store.remove(job) } } label: { Label("Remove from this list", systemImage: "xmark") }
        }
    }
}

struct JobRow: View {
    @Environment(Store.self) private var store
    let job: Job
    var onOpen: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 12) {
            if let onOpen {
                Button(action: onOpen) { summary }
                    .buttonStyle(.plain)
                    .accessibilityHint(job.status == .finished && job.warning == nil ? "Plays the file" : "Shows details and the yt-dlp log")
            } else {
                summary
            }

            Group {
                switch job.status {
                case .error, .cancelled, .interrupted:
                    Button { store.retry(job) } label: { Image(systemName: "arrow.clockwise") }
                        .accessibilityLabel(job.status == .interrupted ? "Resume" : "Try again")
                case .finished:
                    if let file = job.files.first {
                        ShareLink(item: file) { Image(systemName: "square.and.arrow.up") }
                            .accessibilityLabel("Share")
                    }
                default:
                    Button { store.cancel(job) } label: { Image(systemName: "xmark") }
                        .accessibilityLabel("Cancel download")
                        .disabled(job.cancelRequested)
                }
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.circle)
            // Cancel and Share are there when needed; only starting again is worth the accent.
            .tint(job.isResumable ? .accentText : .textSecondary)
            .frame(minWidth: 44, minHeight: 44)
        }
        .padding(.leading, 12)
        .padding(.trailing, 8)
        .padding(.vertical, 8)
    }

    private var summary: some View {
        HStack(spacing: 12) {
            Thumbnail(url: job.thumbnail, isAudio: job.isAudio)
                .frame(width: 88, height: 50)
                .clipShape(.rect(cornerRadius: 8, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(job.title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Color.textPrimary)
                    .lineLimit(job.isRunning ? 1 : 2)
                status
            }
            Spacer(minLength: 0)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var status: some View {
        switch job.status {
        case .finished:
            if let warning = job.warning {
                Label(warning, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(Color.statusWarning).lineLimit(2)
            } else {
                Label {
                    // Drops "Saved" (the tick says it) before it would ever clip a size.
                    ViewThatFits(in: .horizontal) {
                        Text(savedLine(saved: true))
                        Text(savedLine(saved: false))
                        Text(savedLine(saved: false)).lineLimit(2)
                    }
                    .foregroundStyle(Color.textSecondary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .accessibilityLabel(savedLine(saved: true))
                } icon: {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.statusSuccess)
                }
                .font(.caption)
            }
        case .error:
            Label {
                Text(friendlyError(job.error)).foregroundStyle(Color.textSecondary)
            } icon: {
                Image(systemName: "exclamationmark.circle.fill").foregroundStyle(Color.statusError)
            }
            .font(.caption)
            .lineLimit(2)
        case .interrupted:
            Text(job.progress > 0.01 ? "Stopped at \(Int(job.progress * 100))%"
                                     : "Not started yet")
                .font(.caption).foregroundStyle(Color.textSecondary).monospacedDigit().lineLimit(2)
        case .cancelled:
            Text("Cancelled").font(.caption).foregroundStyle(Color.textSecondary)
        case .queued:
            Text("Waiting · \(job.shortSummary ?? job.summary)")
                .font(.caption).foregroundStyle(Color.textSecondary).monospacedDigit().lineLimit(1)
        case .processing:
            // Processing has no byte count: show FFmpeg's own progress when it gives one.
            if let step = job.stepProgress {
                ProgressView(value: step).tint(.accentFill)
            } else {
                ProgressView().progressViewStyle(.linear).tint(.accentFill)
            }
            Text(job.phase).font(.caption).foregroundStyle(Color.textSecondary).lineLimit(1)
        default:
            ProgressView(value: job.progress)
                .tint(.accentFill)
            ViewThatFits(in: .horizontal) {
                Text(statusLine(full: true))
                Text(statusLine(full: false))
                Text("\(Int(job.progress * 100))%")
            }
            .font(.caption)
            .foregroundStyle(Color.textSecondary)
            .monospacedDigit()
            .lineLimit(1)
            .accessibilityLabel(statusLine(full: true))
        }
    }

    /// "Saved · 858p MP4 · 81.5 MB"
    private func savedLine(saved: Bool) -> String {
        var bits = saved ? ["Saved"] : []
        bits.append(job.shortSummary ?? job.summary)
        if let size = job.savedSize { bits.append(ByteCountFormatter.string(fromByteCount: size, countStyle: .file)) }
        return bits.joined(separator: " · ")
    }

    /// "Downloading video (1 of 2) · 26% · 12 MB/s · 0:40 left"; without the phase when space is short.
    private func statusLine(full: Bool) -> String {
        var bits = full || job.status != .downloading || job.cancelRequested ? [job.phase] : []
        if job.status == .downloading, !job.cancelRequested {
            bits.append("\(Int(job.progress * 100))%")
            if let s = job.speed, s > 0 { bits.append(s.bytesText + "/s") }
            if let e = job.eta, e > 0 { bits.append(e.durationText + " left") }
        }
        return bits.joined(separator: " · ")
    }
}

struct JobDetail: View {
    @Environment(\.dismiss) private var dismiss
    let job: Job

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent("Status", value: job.status.rawValue.capitalized)
                    LabeledContent("Chosen", value: job.summary)
                        .monospacedDigit()
                    if let err = job.error {
                        if friendlyError(err) != err {
                            Text(friendlyError(err)).foregroundStyle(Color.textPrimary)
                        }
                        Text(err).font(.footnote).foregroundStyle(Color.statusError).textSelection(.enabled)
                    }
                    if let warning = job.warning {
                        Text(warning).foregroundStyle(Color.statusWarning).textSelection(.enabled)
                    }
                    Text(job.url).font(.footnote).foregroundStyle(Color.textSecondary).textSelection(.enabled)
                }
                .surfaceRows()
                if !job.files.isEmpty {
                    Section("Files") {
                        ForEach(job.files, id: \.self) { file in
                            ShareLink(item: file) {
                                Label(file.lastPathComponent, systemImage: "doc")
                            }
                        }
                    }
                    .surfaceRows()
                }
                Section {
                    Text(job.log.isEmpty ? "Nothing yet" : job.log.joined(separator: "\n"))
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                } header: {
                    HStack {
                        Text("yt-dlp log")
                        Spacer()
                        Button("Copy") { UIPasteboard.general.string = job.log.joined(separator: "\n") }
                            .font(.caption)
                    }
                } footer: {
                    Text("If something fails, copy this log into an issue on GitHub.")
                }
                .surfaceRows()
            }
            .scrollContentBackground(.hidden)
            .canvasBackground()
            .navigationTitle(job.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}

/// A remote thumbnail, or a calm media-aware placeholder when there isn't one.
struct Thumbnail: View {
    let url: String?
    var isAudio = false

    var body: some View {
        if let url, let u = URL(string: url) {
            AsyncImage(url: u) { $0.resizable().aspectRatio(contentMode: .fill) } placeholder: { placeholder }
        } else {
            placeholder
        }
    }

    private var placeholder: some View {
        Color.bgField
            .overlay(Image(systemName: isAudio ? "waveform" : "film").foregroundStyle(Color.textSecondary))
    }
}

/// yt-dlp's errors in plain words, for the row. The raw text and the log stay in JobDetail.
func friendlyError(_ raw: String?) -> String {
    guard let raw, !raw.isEmpty else { return "The download failed. Tap for details." }
    let text = raw.lowercased()
    func has(_ needles: String...) -> Bool { needles.contains { text.contains($0) } }
    if has("http error 403", "403: forbidden") {
        return "The site refused the download. Try again, or check for a yt-dlp update in Settings."
    }
    if has("http error 404", "404: not found") { return "The site couldn't find this video. It may have been removed." }
    if has("http error 429", "too many requests") { return "The site is limiting downloads. Wait a few minutes, then try again." }
    if has("sign in", "log in", "login required", "cookies", "private video", "members-only", "age-restricted", "confirm your age") {
        return "This video needs a signed-in account. Alembic downloads only public videos."
    }
    if has("not available in your country", "geo restrict", "geo-restrict", "blocked it in your country") {
        return "This video isn't available in your region."
    }
    if has("timed out", "timeout") { return "The connection timed out. Check your internet, then try again." }
    if has("network is unreachable", "internet connection appears to be offline", "connection reset", "errno 8", "nodename nor servname") {
        return "Couldn't reach the site. Check your internet, then try again."
    }
    if has("no space left") { return "Your iPhone is out of space. Free some up, then try again." }
    if has("unsupported url") { return "Alembic can't download from this page." }
    if has("video unavailable", "this video is unavailable", "has been removed") { return "This video is unavailable." }
    return raw
}
