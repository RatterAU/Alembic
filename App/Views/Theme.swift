import SwiftUI
import UIKit

// The "Optical Instrument" palette and the few shared building blocks every screen
// uses. The decisions behind them are written down in DESIGN.md.

extension Color {
    private static func dynamic(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255,
                           green: CGFloat((hex >> 8) & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255,
                           alpha: 1)
        })
    }

    /// Page background behind every tab.
    static let bgCanvas = dynamic(0xF4F5F7, 0x0B0D10)
    /// Cards and grouped rows.
    static let bgSurface = dynamic(0xFFFFFF, 0x16191F)
    /// Text fields, thumbnails without an image, tags.
    static let bgField = dynamic(0xECEDF0, 0x20242C)
    static let textPrimary = dynamic(0x111318, 0xF2F4F8)
    static let textSecondary = dynamic(0x5A606D, 0x9BA2B0)
    static let hairline = dynamic(0xE2E4E9, 0x282C35)
    /// Fill behind white text: the one prominent button on a screen.
    static let accentFill = dynamic(0x0B57D0, 0x1D6FE8)
    /// Accent as text or an icon (the global tint). Never put white text on it.
    static let accentText = dynamic(0x0B57D0, 0x6BA8FF)
    static let statusSuccess = dynamic(0x18794E, 0x3DD68C)
    static let statusWarning = dynamic(0xB25000, 0xFFB224)
    static let statusError = dynamic(0xC62828, 0xFF6B6B)
}

// MARK: - Surfaces

private struct SurfaceCard: ViewModifier {
    let padding: CGFloat
    @Environment(\.displayScale) private var scale

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.bgSurface, in: shape)
            .overlay(shape.strokeBorder(Color.hairline, lineWidth: 1 / scale))
    }
}

extension View {
    /// A flat surface with a one-pixel hairline. No shadows: elevation comes from
    /// the surface/canvas contrast alone. Liquid Glass stays on floating controls.
    func card(padding: CGFloat = 16) -> some View {
        modifier(SurfaceCard(padding: padding))
    }

    /// List and Form rows on the palette's surface, with hairline separators.
    func surfaceRows() -> some View {
        listRowBackground(Color.bgSurface)
            .listRowSeparatorTint(Color.hairline)
    }

    /// The flat canvas every tab sits on.
    func canvasBackground() -> some View {
        background(Color.bgCanvas.ignoresSafeArea())
    }
}

/// A true one-pixel rule in the hairline colour.
struct Hairline: View {
    var leading: CGFloat = 0
    @Environment(\.displayScale) private var scale
    var body: some View {
        Color.hairline
            .frame(height: 1 / scale)
            .padding(.leading, leading)
            .accessibilityHidden(true)
    }
}

// MARK: - Grouped rows

/// A titled group of rows on one surface, separated by hairlines: the same grammar
/// as an inset-grouped list, for screens that scroll cards.
struct PanelSection<Content: View, Footer: View>: View {
    var title: String?
    @ViewBuilder var content: Content
    @ViewBuilder var footer: Footer

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title {
                Text(title)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.textSecondary)
                    .padding(.horizontal, 16)
                    .accessibilityAddTraits(.isHeader)
            }
            VStack(spacing: 0) {
                Group(subviews: content) { rows in
                    ForEach(rows) { row in
                        row.panelRow()
                        if row.id != rows.last?.id { Hairline(leading: 16) }
                    }
                }
            }
            .card(padding: 0)
            footer
                .font(.footnote)
                .foregroundStyle(Color.textSecondary)
                .padding(.horizontal, 16)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

extension PanelSection where Footer == EmptyView {
    init(_ title: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
        self.footer = EmptyView()
    }
}

extension PanelSection {
    init(_ title: String? = nil, @ViewBuilder content: () -> Content, @ViewBuilder footer: () -> Footer) {
        self.title = title
        self.content = content()
        self.footer = footer()
    }
}

extension View {
    /// Row metrics: 16 pt side margins, at least a 44 pt touch target.
    func panelRow() -> some View {
        padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
    }
}

/// Title with an optional icon in a fixed-width column, so titles in a group line up.
struct RowLabel: View {
    let title: String
    var icon: String?
    @Environment(\.dynamicTypeSize) private var typeSize

    init(_ title: String, icon: String? = nil) {
        self.title = title
        self.icon = icon
    }

    var body: some View {
        HStack(spacing: 12) {
            // Dropped at accessibility sizes: it outgrows its column, and the title needs the width.
            if let icon, !typeSize.isAccessibilitySize {
                Image(systemName: icon)
                    .foregroundStyle(Color.textSecondary)
                    .frame(width: 24)
                    .accessibilityHidden(true)
            }
            Text(title)
        }
    }
}

/// DisclosureGroup drawn as a row: label, a short summary of what's inside, and a
/// chevron. Its rows open underneath, separated by hairlines like any other group.
struct RowDisclosureStyle: DisclosureGroupStyle {
    var summary: String?

    func makeBody(configuration: Configuration) -> some View {
        VStack(spacing: 0) {
            Button {
                withAnimation(.smooth) { configuration.isExpanded.toggle() }
            } label: {
                DisclosureHeader(summary: configuration.isExpanded ? nil : summary,
                                 isExpanded: configuration.isExpanded) { configuration.label }
                .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityValue(configuration.isExpanded ? "Expanded" : "Collapsed\(summary.map { ", " + $0 } ?? "")")
            .accessibilityHint(configuration.isExpanded ? "Hides these options" : "Shows these options")

            if configuration.isExpanded {
                Group(subviews: configuration.content) { rows in
                    ForEach(rows) { row in
                        Hairline().padding(.vertical, 10)
                        row.frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
                    }
                }
            }
        }
    }
}

/// The closed or open row itself. The summary sits under the title at accessibility sizes.
private struct DisclosureHeader<Title: View>: View {
    let summary: String?
    let isExpanded: Bool
    @ViewBuilder let title: Title
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let stacked = typeSize.isAccessibilitySize
        let layout = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 8))
        HStack(spacing: 8) {
            layout {
                title.foregroundStyle(Color.textPrimary)
                if !stacked { Spacer(minLength: 8) }
                if let summary {
                    Text(summary)
                        .foregroundStyle(Color.textSecondary)
                        .monospacedDigit()
                        .lineLimit(stacked ? 2 : 1)
                }
            }
            if stacked { Spacer(minLength: 8) }
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.textSecondary)
                .rotationEffect(.degrees(isExpanded ? 90 : 0))
                .accessibilityHidden(true)
        }
    }
}

// MARK: - Download bar

private struct BottomBarFade: ViewModifier {
    static let height: CGFloat = 24

    func body(content: Content) -> some View {
        content
            .padding(.top, Self.height)
            .frame(maxWidth: .infinity)
            .background {
                VStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .bgCanvas], startPoint: .top, endPoint: .bottom)
                        .frame(height: Self.height)
                    Color.bgCanvas
                }
                .ignoresSafeArea(edges: .bottom)
                // Rows passing under the fade stay tappable.
                .allowsHitTesting(false)
            }
    }
}

extension View {
    /// Behind the floating Download bar: page text fades into the canvas, with no hard edge.
    func bottomBarFade() -> some View { modifier(BottomBarFade()) }
}

/// What the Download bar shows. The panel that owns the selection publishes it;
/// DownloadView pins it above the tab bar, or draws it under the panel at
/// accessibility text sizes, where pinned it would cover most of the screen.
struct DownloadBarSpec: Equatable {
    var summary: String
    var size: String?
    var problem: String?
    var note: String?
    var footnote: String?
    var title: String
    var disabled: Bool
    var offersContainerFix: Bool
    var action: () -> Void

    static func == (a: Self, b: Self) -> Bool {
        a.summary == b.summary && a.size == b.size && a.problem == b.problem && a.note == b.note
            && a.footnote == b.footnote && a.title == b.title && a.disabled == b.disabled
            && a.offersContainerFix == b.offersContainerFix
    }
}

struct DownloadBarKey: PreferenceKey {
    static var defaultValue: DownloadBarSpec? { nil }
    static func reduce(value: inout DownloadBarSpec?, nextValue: () -> DownloadBarSpec?) {
        value = value ?? nextValue()
    }
}

struct DownloadBar: View {
    let spec: DownloadBarSpec
    @AppStorage("container") private var container: Container = .mp4
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let problem = spec.problem {
                Label(problem, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(Color.statusWarning)
                if spec.offersContainerFix {
                    let fixes = typeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                        : AnyLayout(HStackLayout(spacing: 8))
                    fixes {
                        Button("Use MP4") { withAnimation { container = .mp4 } }
                        Button("Use MKV") { withAnimation { container = .mkv } }
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .font(.footnote.weight(.semibold))
                }
            } else if let note = spec.note {
                Label(note, systemImage: "info.circle")
                    .font(.footnote)
                    .foregroundStyle(Color.textSecondary)
            }
            if let footnote = spec.footnote {
                Text(footnote).font(.footnote).foregroundStyle(Color.textSecondary)
            }
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 10) {
                    details
                    button.frame(maxWidth: .infinity)
                }
            } else {
                HStack(spacing: 12) {
                    details
                    Spacer(minLength: 0)
                    button
                }
            }
        }
        .card(padding: 14)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(spec.summary)
                .font(.caption)
                .foregroundStyle(Color.textSecondary)
                .monospacedDigit()
                .lineLimit(typeSize.isAccessibilitySize ? 4 : 2)
                .fixedSize(horizontal: false, vertical: true)
            if let size = spec.size {
                Text(size)
                    .font(.headline)
                    .monospacedDigit()
                    .foregroundStyle(Color.textPrimary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private struct TitleOnlyWhen: LabelStyle {
        let titleOnly: Bool
        init(_ titleOnly: Bool) { self.titleOnly = titleOnly }
        func makeBody(configuration: Configuration) -> some View {
            if titleOnly { configuration.title } else { Label(configuration) }
        }
    }

    private var button: some View {
        Button(action: spec.action) {
            // At accessibility sizes the word matters more than the arrow.
            Label(spec.title, systemImage: "arrow.down")
                .labelStyle(TitleOnlyWhen(typeSize.isAccessibilitySize))
                .font(.headline)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 6)
                .frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : nil)
        }
        .buttonStyle(.glassProminent)
        .controlSize(.large)
        .tint(.accentFill)
        .disabled(spec.disabled)
    }
}

// MARK: - Formatting

extension Date {
    /// "Just now", "5 min ago", "3 hr ago", "2 days ago", then "12 Dec".
    /// Short enough to share a line with a duration and a size.
    var compactAge: String {
        let seconds = Date().timeIntervalSince(self)
        if seconds < 60 { return "Just now" }
        if seconds < 7 * 86_400 {
            return formatted(.relative(presentation: .numeric, unitsStyle: .abbreviated))
        }
        let sameYear = Calendar.current.isDate(self, equalTo: .now, toGranularity: .year)
        return sameYear ? formatted(.dateTime.day().month(.abbreviated))
                        : formatted(.dateTime.day().month(.abbreviated).year())
    }
}
