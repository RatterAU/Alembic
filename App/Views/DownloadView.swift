import SwiftUI
import UIKit

struct DownloadView: View {
    @Environment(Store.self) private var store
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.displayScale) private var displayScale
    @State private var link = ""
    @State private var state: ProbeState = .idle
    @State private var clipboardHasLink = false
    @State private var probeID: String?
    @FocusState private var fieldFocused: Bool

    enum ProbeState {
        case idle
        case loading(String)
        case loaded(ProbeResult, String)
        case failed(String)
    }

    @State private var bar: DownloadBarSpec?
    #if DEBUG
    @State private var debugScroll = ScrollPosition()
    #endif

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if let notice = store.notice {
                        MessageCard(icon: "info.circle.fill", tint: .accentText, title: "yt-dlp", message: notice,
                                    action: ("OK", { withAnimation { store.notice = nil } }))
                    }
                    linkCard
                    switch store.engineState {
                    case .starting:
                        EngineStartingCard()
                    case .failed(let message):
                        MessageCard(icon: "exclamationmark.triangle.fill", tint: .statusWarning,
                                    title: "The engine didn't start", message: message,
                                    action: ("Try with the built-in yt-dlp", { Task { await store.startWithBuiltInYtdlp() } }))
                    case .ready:
                        content
                    }
                    if !store.jobs.isEmpty { DownloadsSection() }
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 24)
                .frame(maxWidth: 680)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            // The pinned bar draws its own fade; the system edge effect would add a hard line.
            .scrollEdgeEffectHidden(pinnedBar != nil, for: .bottom)
            .contentMargins(.bottom, pinnedBar == nil ? 0 : 12, for: .scrollContent)
            #if DEBUG
            // Simulator screenshots only: `-AlembicScrollBottom` scrolls to the end once a link is read.
            .scrollPosition($debugScroll)
            .onChange(of: bar?.summary) { _, _ in
                // `-AlembicScrollY <points>` stops part of the way down instead.
                let args = ProcessInfo.processInfo.arguments
                let y = args.firstIndex(of: "-AlembicScrollY")
                    .flatMap { $0 + 1 < args.count ? Double(args[$0 + 1]) : nil } ?? 0
                guard args.contains("-AlembicScrollBottom") || y > 0 else { return }
                Task {
                    try? await Task.sleep(for: .seconds(1))
                    if y > 0 { debugScroll.scrollTo(y: y) } else { debugScroll.scrollTo(edge: .bottom) }
                }
            }
            #endif
            .canvasBackground()
            .onPreferenceChange(DownloadBarKey.self) { bar = $0 }
            .safeAreaBar(edge: .bottom) {
                if let pinnedBar {
                    DownloadBar(spec: pinnedBar)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 8)
                        .frame(maxWidth: 680)
                        .bottomBarFade()
                }
            }
            .navigationTitle("Alembic")
            .task { await refreshClipboardHint() }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
                Task { await refreshClipboardHint() }
            }
            .onChange(of: store.pendingLink, initial: true) { _, new in
                if let new {
                    link = new
                    store.pendingLink = nil
                    probe()
                }
            }
            .onChange(of: store.engineState) { _, new in
                if new == .ready, case .loading = state { probe() }
            }
            .sensoryFeedback(.success, trigger: store.libraryRevision)
        }
    }

    /// The Download bar is pinned only at standard text sizes.
    private var pinnedBar: DownloadBarSpec? { typeSize.isAccessibilitySize ? nil : bar }

    // MARK: link entry

    private var hasLink: Bool { !link.trimmingCharacters(in: .whitespaces).isEmpty }

    /// The field still holds the link whose details are showing.
    private var showsLoadedLink: Bool {
        if case .loaded(_, let url) = state { return url == link.trimmingCharacters(in: .whitespacesAndNewlines) }
        return false
    }

    private var linkCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Image(systemName: "link")
                        .foregroundStyle(Color.textSecondary)
                        .accessibilityHidden(true)
                    TextField("Paste a link", text: $link)
                        .textContentType(.URL)
                        .keyboardType(.URL)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .submitLabel(.go)
                        .focused($fieldFocused)
                        .onSubmit { probe() }
                    if !link.isEmpty {
                        Button {
                            cancelProbe()
                            link = ""
                            state = .idle
                        } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(Color.textSecondary)
                        }
                        .buttonStyle(.plain)
                        .frame(minWidth: 44, minHeight: 44)
                        .accessibilityLabel("Clear link")
                    }
                }
                .padding(.leading, 14)
                .padding(.trailing, link.isEmpty ? 14 : 0)
                .frame(minHeight: 48)
                .background(Color.bgField, in: .rect(cornerRadius: 12, style: .continuous))

                // One prominent action at a time: Paste while the field is empty,
                // Look up once there's a link. PasteButton never shows the paste prompt.
                // Stacked and full width at accessibility sizes, so no label breaks mid-word.
                let actions = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                    : AnyLayout(HStackLayout(spacing: 12))
                actions {
                    if hasLink {
                        if typeSize.isAccessibilitySize {
                            PasteButton(payloadType: String.self, onPaste: paste)
                                .labelStyle(.titleAndIcon)
                                .buttonBorderShape(.capsule)
                                .controlSize(.large)
                                .tint(Color(.systemGray))
                        } else {
                            PasteButton(payloadType: String.self, onPaste: paste)
                                .labelStyle(.iconOnly)
                                .buttonBorderShape(.circle)
                                .tint(Color(.systemGray))
                        }
                        if showsLoadedLink {
                            // Already looked up: Download (in the bar below) is the one prominent action.
                            if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                            lookUpAgain
                        } else {
                            Button { probe() } label: {
                                Label("Look up", systemImage: "arrow.right")
                                    .font(.headline)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.glassProminent)
                            .controlSize(.large)
                            .tint(.accentFill)
                            .disabled(store.updating)
                        }
                    } else {
                        PasteButton(payloadType: String.self, onPaste: paste)
                            .labelStyle(.titleAndIcon)
                            .buttonBorderShape(.capsule)
                            .controlSize(.large)
                            .tint(.accentFill)
                        if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                    }
                }
            }
            .card()

            Group {
                if store.updating {
                    Label("Updating yt-dlp…", systemImage: "arrow.triangle.2.circlepath")
                } else if clipboardHasLink, link.isEmpty {
                    Label("You've copied a link. Tap Paste to use it.", systemImage: "doc.on.clipboard")
                } else if case .idle = state, store.jobs.isEmpty, store.engineState == .ready {
                    Text("Works with YouTube, X, Instagram, Reddit, TikTok and most other sites. Downloads are saved to the Files app.")
                }
            }
            .font(.footnote)
            .foregroundStyle(Color.textSecondary)
            .padding(.horizontal, 16)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// A quiet capsule, drawn the same way in Light and Dark.
    private var lookUpAgain: some View {
        Button { probe() } label: {
            Label("Look up again", systemImage: "arrow.clockwise")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Color.accentText)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, 14)
                .frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : nil, minHeight: 44)
                .background(Color.bgField, in: .capsule)
                .overlay(Capsule().strokeBorder(Color.hairline, lineWidth: 1 / displayScale))
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .disabled(store.updating)
        .opacity(store.updating ? 0.5 : 1)
    }

    private func paste(_ strings: [String]) {
        guard let text = strings.first else { return }
        Task { @MainActor in
            link = extractLink(text) ?? text
            probe()
        }
    }

    @ViewBuilder
    private var content: some View {
        switch state {
        case .idle:
            EmptyView()
        case .loading(let url):
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                : AnyLayout(HStackLayout(spacing: 12))
            layout {
                ProgressView()
                VStack(alignment: .leading, spacing: 2) {
                    Text("Reading the link…")
                        .font(.headline)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Text(url).font(.footnote).foregroundStyle(Color.textSecondary).lineLimit(1)
                }
                if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                Button {
                    cancelProbe()
                    state = .idle
                } label: {
                    Text("Cancel")
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : nil)
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
            }
            .card()
        case .failed(let message):
            MessageCard(icon: "exclamationmark.circle.fill", tint: .statusWarning,
                        title: "Couldn't read that link", message: message,
                        action: ("Try again", { probe() }))
        case .loaded(let info, let url):
            if info.isPlaylist {
                PlaylistPanel(info: info) { state = .idle; link = "" }
            } else {
                if info.in_playlist == true {
                    Button { probe(playlist: true) } label: {
                        let row = typeSize.isAccessibilitySize
                            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                            : AnyLayout(HStackLayout(spacing: 8))
                        row {
                            RowLabel("Part of a playlist", icon: "list.bullet.rectangle")
                                .foregroundStyle(Color.textPrimary)
                            if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
                            Text("Show all").foregroundStyle(Color.accentText)
                            if !typeSize.isAccessibilitySize {
                                Image(systemName: "chevron.right")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(Color.textSecondary)
                            }
                        }
                        .font(.subheadline)
                        .panelRow()
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .card(padding: 0)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("This video is part of a playlist. Show the whole playlist")
                    .accessibilityAddTraits(.isButton)
                }
                MediaPanel(info: info, url: url) {
                    state = .idle
                    link = ""
                }
                .id(url)
            }
            // Scrolls with the page at accessibility sizes; otherwise pinned above the tab bar.
            if typeSize.isAccessibilitySize, let bar { DownloadBar(spec: bar) }
        }
    }

    private func probe(playlist: Bool = false) {
        fieldFocused = false
        let raw = link.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = extractLink(raw) ?? (raw.isEmpty ? nil : raw) else { return }
        cancelProbe()
        link = url
        guard url.lowercased().hasPrefix("http://") || url.lowercased().hasPrefix("https://") else {
            state = .failed("Paste a link that starts with https://")
            return
        }
        state = .loading(url)
        guard store.engineState == .ready else { return } // resumes when the engine is up
        let id = UUID().uuidString
        probeID = id
        Task {
            do {
                let info = try await Engine.shared.call("probe", ["url": url, "playlist": playlist, "probe_id": id],
                                                        as: ProbeResult.self)
                if probeID == id {
                    probeID = nil
                    withAnimation(.smooth) { state = .loaded(info, url) }
                }
            } catch {
                if probeID == id {
                    probeID = nil
                    state = .failed(error.localizedDescription)
                }
            }
        }
    }

    /// Stops a look-up that's still running, so it doesn't keep loading pages for nothing.
    private func cancelProbe() {
        guard let id = probeID else { return }
        probeID = nil
        Task { try? await Engine.shared.call("cancel_probe", ["probe_id": id]) }
    }

    private func refreshClipboardHint() async {
        let patterns = try? await UIPasteboard.general.detectedPatterns(for: [\.probableWebURL])
        clipboardHasLink = patterns?.contains(\.probableWebURL) ?? false
    }
}

/// Pulls the first http(s) link out of shared text ("Check this out https://…").
func extractLink(_ text: String) -> String? {
    guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
    let range = NSRange(text.startIndex..., in: text)
    return detector.matches(in: text, range: range)
        .compactMap(\.url)
        .first { $0.scheme == "http" || $0.scheme == "https" }?
        .absoluteString
}

// MARK: - Small cards

struct EngineStartingCard: View {
    var body: some View {
        HStack(spacing: 12) {
            ProgressView()
            Text("Starting yt-dlp…").foregroundStyle(Color.textSecondary)
        }
        .card()
    }
}

struct MessageCard: View {
    let icon: String
    let tint: Color
    let title: String
    let message: String
    var action: (String, () -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label {
                Text(title).foregroundStyle(Color.textPrimary)
            } icon: {
                Image(systemName: icon).foregroundStyle(tint)
            }
            .font(.headline)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(Color.textSecondary)
                .textSelection(.enabled)
            if let action {
                Button(action.0, action: action.1)
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
            }
        }
        .card()
    }
}
