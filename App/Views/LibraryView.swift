import AVFoundation
import AVKit
import Photos
import SwiftUI

struct LibraryItem: Identifiable, Hashable, Sendable {
    let url: URL
    let size: Int64
    let date: Date
    var id: URL { url }

    init(url: URL, size: Int64, date: Date) {
        self.url = url
        self.size = size
        self.date = date
    }

    /// A file on disk, or nil if it's gone (deleted in the Files app, say).
    init?(file: URL) {
        guard let v = try? file.resourceValues(forKeys: [.fileSizeKey, .creationDateKey]) else { return nil }
        self.init(url: file, size: Int64(v.fileSize ?? 0), date: v.creationDate ?? .distantPast)
    }

    var ext: String { url.pathExtension.lowercased() }
    var isAudio: Bool { LibraryItem.audioExts.contains(ext) }
    /// "Title [abc123] 1080p.mp4" -> "Title"
    var title: String {
        let name = url.deletingPathExtension().lastPathComponent
        return name.replacingOccurrences(of: #"\s*\[[^\]]+\](\s+\d+p)?(\s+\(\d+\))?$"#, with: "", options: .regularExpression)
    }
    var canSaveToPhotos: Bool { ["mp4", "m4v", "mov"].contains(ext) }
    var canConvertToMP4: Bool { ["mkv", "webm"].contains(ext) }

    static let videoExts: Set<String> = ["mp4", "m4v", "mov", "mkv", "webm"]
    static let audioExts: Set<String> = ["m4a", "mp3", "opus", "ogg", "oga", "flac", "wav", "aac"]
}

@MainActor
@Observable
final class Library {
    var items: [LibraryItem] = []
    var loaded = false

    func reload() async {
        let root = Store.downloadsFolder
        items = await Task.detached(priority: .userInitiated) { Self.scan(root) }.value
        loaded = true
    }

    nonisolated private static func scan(_ root: URL) -> [LibraryItem] {
        let keys: [URLResourceKey] = [.fileSizeKey, .creationDateKey, .isRegularFileKey]
        var found: [LibraryItem] = []
        if let e = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys,
                                                  options: [.skipsHiddenFiles, .skipsPackageDescendants]) {
            for case let url as URL in e {
                if url.lastPathComponent == "Inbox" { e.skipDescendants(); continue }
                let ext = url.pathExtension.lowercased()
                guard LibraryItem.videoExts.contains(ext) || LibraryItem.audioExts.contains(ext),
                      let v = try? url.resourceValues(forKeys: Set(keys)), v.isRegularFile == true else { continue }
                found.append(LibraryItem(url: url, size: Int64(v.fileSize ?? 0), date: v.creationDate ?? .distantPast))
            }
        }
        return found.sorted { $0.date > $1.date }
    }

    func delete(_ item: LibraryItem) {
        try? FileManager.default.removeItem(at: item.url)
        LibraryMeta.shared.forget(item.url)
        items.removeAll { $0 == item }
    }

    var totalSize: Int64 { items.reduce(0) { $0 + $1.size } }
}

struct LibraryView: View {
    @Environment(Store.self) private var store
    @State private var library = Library()
    @State private var filter = Filter.all
    @AppStorage("librarySort") private var sort = Sort.newest
    @State private var search = ""
    @State private var playing: LibraryItem?
    @State private var confirmDelete: LibraryItem?
    @State private var converting: Set<URL> = []
    @State private var toast: String?

    enum Filter: String, CaseIterable {
        case all = "All", video = "Video", audio = "Audio"
        var icon: String {
            switch self {
            case .all: "square.stack"
            case .video: "film"
            case .audio: "waveform"
            }
        }
    }

    enum Sort: String, CaseIterable {
        case newest = "Newest first", name = "Name", largest = "Largest first"
        var icon: String {
            switch self {
            case .newest: "clock"
            case .name: "textformat"
            case .largest: "internaldrive"
            }
        }
    }

    private var shown: [LibraryItem] {
        let matching = library.items.filter { item in
            (filter == .all || (filter == .audio) == item.isAudio)
                && (search.isEmpty || item.title.localizedCaseInsensitiveContains(search))
        }
        switch sort {
        case .newest: return matching // the scan's own order
        case .name: return matching.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        case .largest: return matching.sorted { $0.size > $1.size }
        }
    }

    private var activeJobs: [Job] { store.jobs.filter(\.isActive) }

    var body: some View {
        NavigationStack {
            List {
                if !activeJobs.isEmpty {
                    Section("Downloading") {
                        ForEach(activeJobs) { JobRow(job: $0) }
                            .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
                    }
                    .surfaceRows()
                }
                if !shown.isEmpty {
                    Section {
                        ForEach(shown) { item in
                            Button { playing = item } label: {
                                LibraryRow(item: item, converting: converting.contains(item.url))
                            }
                            .buttonStyle(.plain)
                            .contextMenu { menu(for: item) }
                            .swipeActions {
                                Button(role: .destructive) { confirmDelete = item } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                        }
                    } footer: {
                        Text("\(library.items.count) \(library.items.count == 1 ? "file" : "files") · \(ByteCountFormatter.string(fromByteCount: library.totalSize, countStyle: .file)) · also in the Files app")
                            .monospacedDigit()
                    }
                    .surfaceRows()
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .overlay {
                if library.loaded, library.items.isEmpty, activeJobs.isEmpty {
                    ContentUnavailableView {
                        Label("Nothing here yet", systemImage: "square.stack")
                    } description: {
                        Text("Finished downloads appear here, and in the Files app.")
                    } actions: {
                        Button { store.requestedTab = .download } label: {
                            Label("Download a video", systemImage: "arrow.down")
                                .font(.headline)
                        }
                        .buttonStyle(.glassProminent)
                        .controlSize(.large)
                        .tint(.accentFill)
                    }
                } else if !library.items.isEmpty, shown.isEmpty, !search.isEmpty {
                    ContentUnavailableView.search(text: search)
                } else if !library.items.isEmpty, shown.isEmpty, activeJobs.isEmpty {
                    ContentUnavailableView {
                        Label(filter == .audio ? "No audio files" : "No videos", systemImage: filter.icon)
                    } actions: {
                        Button("Show everything") { filter = .all }
                    }
                }
            }
            .searchable(text: $search, prompt: "Search downloads")
            .navigationTitle("Library")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Show", selection: $filter) {
                            ForEach(Filter.allCases, id: \.self) { f in
                                Label(f.rawValue, systemImage: f.icon).tag(f)
                            }
                        }
                        Picker("Sort by", selection: $sort) {
                            ForEach(Sort.allCases, id: \.self) { s in
                                Label(s.rawValue, systemImage: s.icon).tag(s)
                            }
                        }
                    } label: {
                        // Title and icon both: toolbars otherwise show only the icon.
                        HStack(spacing: 6) {
                            Image(systemName: "line.3.horizontal.decrease")
                            Text(filter.rawValue)
                        }
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 4)
                    }
                    .accessibilityLabel("Show and sort")
                    .accessibilityValue(filter.rawValue)
                }
            }
            .canvasBackground()
            .overlay(alignment: .bottom) {
                if let toast {
                    Text(toast)
                        .font(.subheadline.weight(.medium))
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .glassEffect(.regular, in: .capsule)
                        .padding(.bottom, 20)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .confirmationDialog("Delete “\(confirmDelete?.title ?? "")”?", isPresented: Binding(
                get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } }
            ), titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    if let item = confirmDelete { withAnimation { library.delete(item) } }
                }
            } message: {
                Text("It's removed from your iPhone, including the Files app.")
            }
        }
        .task { await library.reload() }
        .onChange(of: store.libraryRevision) { _, _ in Task { await library.reload() } }
        .fullScreenCover(item: $playing) { item in
            PlayerScreen(item: item, canConvert: store.engineState == .ready && !converting.contains(item.url)) {
                converting.insert(item.url)
                defer { converting.remove(item.url) }
                try await store.convertToMP4(item.url)
                show("Saved an MP4 copy")
            }
        }
        #if DEBUG
        .onChange(of: library.items) { _, items in
            // Simulator screenshots only: `-AlembicPlay <file name>` opens that file.
            let args = ProcessInfo.processInfo.arguments
            guard !Self.debugPlayed, let i = args.firstIndex(of: "-AlembicPlay"), i + 1 < args.count,
                  let item = items.first(where: { $0.url.lastPathComponent == args[i + 1] }) else { return }
            Self.debugPlayed = true
            playing = item
        }
        #endif
    }

    @ViewBuilder
    private func menu(for item: LibraryItem) -> some View {
        Button { playing = item } label: { Label("Play", systemImage: "play") }
        ShareLink(item: item.url) { Label("Share or Save to Files", systemImage: "square.and.arrow.up") }
        if item.canSaveToPhotos {
            Button { Task { await saveToPhotos(item) } } label: { Label("Save to Photos", systemImage: "photo.on.rectangle") }
        }
        if item.canConvertToMP4 {
            Button { Task { await convertToMP4(item) } } label: {
                Label("Convert to MP4 (no quality loss)", systemImage: "arrow.triangle.2.circlepath")
            }
            .disabled(converting.contains(item.url) || store.engineState != .ready)
        }
        Divider()
        Button(role: .destructive) { confirmDelete = item } label: { Label("Delete", systemImage: "trash") }
    }

    private func saveToPhotos(_ item: LibraryItem) async {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { show("Allow Photos access in Settings first"); return }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: item.url)
            }
            show("Saved to Photos")
        } catch {
            show("Photos couldn't take this file")
        }
    }

    #if DEBUG
    @MainActor private static var debugPlayed = false
    #endif

    private func convertToMP4(_ item: LibraryItem) async {
        converting.insert(item.url)
        defer { converting.remove(item.url) }
        do {
            try await store.convertToMP4(item.url)
            show("Saved an MP4 copy")
        } catch {
            show(error.localizedDescription)
        }
    }

    private func show(_ message: String) {
        withAnimation(.smooth) { toast = message }
        AccessibilityNotification.Announcement(message).post()
        Task {
            try? await Task.sleep(for: .seconds(2.4))
            withAnimation(.smooth) { toast = nil }
        }
    }
}

struct LibraryRow: View {
    let item: LibraryItem
    var converting = false
    @State private var image: UIImage?
    @State private var duration: Double?
    @State private var watched: Double?

    var body: some View {
        HStack(spacing: 12) {
            // One frame for video and audio alike, so every title starts on the same line.
            ZStack {
                Color.bgField
                if let image {
                    Image(uiImage: image).resizable().aspectRatio(contentMode: .fill)
                } else {
                    Image(systemName: item.isAudio ? "waveform" : "film").foregroundStyle(Color.textSecondary)
                }
            }
            .frame(width: 88, height: 50)
            .overlay(alignment: .bottomLeading) {
                // How far through it you were.
                if let watched {
                    Rectangle().fill(Color.black.opacity(0.5))
                        .overlay(alignment: .leading) {
                            Rectangle().fill(Color.white).frame(width: 88 * watched)
                        }
                        .frame(height: 3)
                }
            }
            .clipShape(.rect(cornerRadius: 8, style: .continuous))
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                Text(item.title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Color.textPrimary)
                    .lineLimit(2)
                HStack(spacing: 6) {
                    Text(item.ext.uppercased())
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(Color.bgField, in: .rect(cornerRadius: 4))
                    if converting {
                        ProgressView().controlSize(.mini)
                        Text("Converting…")
                    } else {
                        Text([duration?.durationText, ByteCountFormatter.string(fromByteCount: item.size, countStyle: .file),
                              item.date.compactAge]
                            .compactMap { $0 }.joined(separator: " · "))
                            .lineLimit(1)
                    }
                }
                .font(.caption)
                .foregroundStyle(Color.textSecondary)
                .monospacedDigit()
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityHint(watched == nil ? "Plays the file" : "Carries on from where you stopped")
        .onReceive(NotificationCenter.default.publisher(for: LibraryMeta.positionChanged)) { _ in updateWatched() }
        .task(id: item) {
            let meta = LibraryMeta.shared.entry(for: item.url)
            let info = await LibraryThumbnails.shared.info(for: item, meta: meta)
            image = info.image
            duration = info.duration
            updateWatched()
        }
    }

    private func updateWatched() {
        guard let position = LibraryMeta.shared.entry(for: item.url)?.position, let duration, duration > 0 else {
            watched = nil
            return
        }
        watched = min(1, position / duration)
    }
}

/// Full-screen player using Apple's own controls (AirPlay, Picture in Picture, scrubbing).
struct PlayerScreen: View {
    let item: LibraryItem
    var canConvert = false
    /// Makes an MP4 copy, or throws why it can't.
    var convert: (() async throws -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var converting = false
    @State private var player: AVPlayer?
    @State private var playable = true
    @State private var artwork: UIImage?
    @State private var convertError: String?

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                if playable, let player {
                    VideoPlayer(player: player) {
                        if item.isAudio {
                            VStack(spacing: 12) {
                                if let artwork {
                                    Image(uiImage: artwork).resizable().aspectRatio(contentMode: .fit)
                                        .frame(maxWidth: 280, maxHeight: 280)
                                        .clipShape(.rect(cornerRadius: 12, style: .continuous))
                                } else {
                                    Image(systemName: "waveform").font(.system(size: 54)).foregroundStyle(.white.opacity(0.8))
                                }
                                Text(item.title).font(.headline).foregroundStyle(.white).multilineTextAlignment(.center)
                            }
                            .padding(32)
                            // Opaque: the system player draws the file's cover too, behind this.
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(.black)
                        }
                    }
                    .ignoresSafeArea(edges: .bottom)
                } else if !playable {
                    ContentUnavailableView {
                        Label("Can't play \(item.ext.uppercased()) here", systemImage: "play.slash")
                    } description: {
                        Text(convertError ?? (item.canConvertToMP4
                             ? "Apple's player doesn't open \(item.ext.uppercased()) files. Convert it to MP4 with no quality loss, or open it in VLC or Infuse."
                             : "This file uses a codec (such as AV1 or Opus) that Apple's player doesn't decode on this device. Open it in VLC or Infuse instead."))
                    } actions: {
                        VStack(spacing: 12) {
                            if item.canConvertToMP4, let convert {
                                Button {
                                    converting = true
                                    Task {
                                        defer { converting = false }
                                        do {
                                            try await convert()
                                            dismiss()
                                        } catch {
                                            convertError = error.localizedDescription
                                        }
                                    }
                                } label: {
                                    HStack(spacing: 8) {
                                        if converting { ProgressView().tint(.white) }
                                        Text(converting ? "Converting…" : "Convert to MP4")
                                    }
                                    .font(.headline)
                                    .frame(minWidth: 200)
                                }
                                .buttonStyle(.glassProminent)
                                .controlSize(.large)
                                .tint(.accentFill)
                                .disabled(converting || !canConvert)
                            }
                            ShareLink(item: item.url) {
                                Label("Open in…", systemImage: "square.and.arrow.up")
                                    .frame(minWidth: 200)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.large)
                            .tint(.white)
                        }
                    }
                    .foregroundStyle(.white)
                }
            }
            .navigationTitle(item.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .primaryAction) { ShareLink(item: item.url) }
            }
        }
        // Black stage in either appearance, so the controls are always the dark ones.
        .preferredColorScheme(.dark)
        .task {
            let asset = AVURLAsset(url: item.url)
            playable = (try? await asset.load(.isPlayable)) ?? false
            if playable {
                try? AVAudioSession.sharedInstance().setCategory(.playback)
                let p = AVPlayer(playerItem: AVPlayerItem(asset: asset))
                if let position = LibraryMeta.shared.entry(for: item.url)?.position {
                    await p.seek(to: CMTime(seconds: position, preferredTimescale: 600))
                }
                // Closed while it was loading: don't start playing behind the library.
                guard !Task.isCancelled else { return }
                player = p
                p.play()
                if item.isAudio {
                    // The cover inside the file; failing that, the library's thumbnail.
                    let covers = AVMetadataItem.metadataItems(from: (try? await asset.load(.commonMetadata)) ?? [],
                                                              filteredByIdentifier: .commonIdentifierArtwork)
                    if let data = try? await covers.first?.load(.dataValue) { artwork = UIImage(data: data) }
                    if artwork != nil { return }
                    artwork = await LibraryThumbnails.shared.info(for: item, meta: LibraryMeta.shared.entry(for: item.url)).image
                }
            }
        }
        .onDisappear {
            guard let player else { return }
            player.pause()
            if let length = player.currentItem?.duration, length.isNumeric {
                LibraryMeta.shared.setPosition(player.currentTime().seconds, of: length.seconds, for: item.url)
            }
        }
    }
}
