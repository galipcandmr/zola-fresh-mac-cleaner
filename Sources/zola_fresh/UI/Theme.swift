import SwiftUI
import AppKit

// =====================================================================
//  zola_fresh Design System — "Pro" (Apple HIG, restrained, premium)
//  Principles: native controls first · SF Pro (not rounded) · one accent ·
//  hairline separators · glass surfaces · tabular numbers · quiet motion.
// =====================================================================

enum KTTheme {
    /// The single accent. Follows the user's system accent color.
    static var accent: Color { sea }

    /// Muted category colors, used ONLY for data (storage bar segments, legend dots, small glyphs).
    static func color(for group: CleanerGroup) -> Color {
        switch group {
        case .creative: return Color(red: 0.62, green: 0.40, blue: 0.95)   // violet — the pro feature
        case .browsers: return Color(red: 0.25, green: 0.56, blue: 0.98)   // blue
        case .system: return Color(red: 0.56, green: 0.58, blue: 0.62)     // graphite
        case .apps: return Color(red: 0.20, green: 0.74, blue: 0.70)       // teal
        case .developer: return Color(red: 0.98, green: 0.62, blue: 0.20)  // amber
        }
    }

    static let freeSpace = Color.primary.opacity(0.08)
    static let hairline = Color(nsColor: .separatorColor)
    static let danger = Color(nsColor: .systemRed)
    static let warning = Color(nsColor: .systemOrange)
    static let success = Color(nsColor: .systemGreen)

    // Layout tokens
    static let radius: CGFloat = 12
    static let radiusLarge: CGFloat = 16
    static let pagePadding: CGFloat = 28
    static let gap: CGFloat = 16

    // Motion: quick, no bounce.
    static let motion: Animation = .smooth(duration: 0.28)
}

// MARK: - Typography

extension Font {
    /// Large thin display numerals (e.g. "324,9 GB"). Light weight reads premium at large sizes.
    static func ktDisplay(_ size: CGFloat = 44, weight: Font.Weight = .light) -> Font {
        .system(size: size, weight: weight, design: .default).monospacedDigit()
    }
    /// Page title, like System Settings pane titles.
    static var ktPageTitle: Font { .system(size: 26, weight: .bold) }
    /// Section header (small caps-like secondary label).
    static var ktSection: Font { .system(size: 11, weight: .semibold) }
    /// Numbers in tables / badges.
    static var ktMono: Font { .system(.body).monospacedDigit() }
}

// MARK: - Surfaces

/// Glass on macOS 26+ (Liquid Glass), vibrant material fallback on 14/15.
struct KTGlass: ViewModifier {
    var radius: CGFloat = KTTheme.radiusLarge
    var interactive = false
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content.glassEffect(interactive ? .regular.interactive() : .regular, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
        } else {
            content
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(KTTheme.hairline.opacity(0.6), lineWidth: 0.5))
        }
    }
}

/// Flat content panel (grouped-form style). The default container for content blocks.
struct KTPanel: ViewModifier {
    var padding: CGFloat = 20
    var radius: CGFloat = KTTheme.radius
    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Color.white.opacity(0.052)))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(KTTheme.hairline.opacity(0.7), lineWidth: 0.5))
    }
}

extension View {
    func ktGlass(radius: CGFloat = KTTheme.radiusLarge, interactive: Bool = false) -> some View { modifier(KTGlass(radius: radius, interactive: interactive)) }
    func ktPanel(padding: CGFloat = 20, radius: CGFloat = KTTheme.radius) -> some View { modifier(KTPanel(padding: padding, radius: radius)) }
    /// Subtle row hover highlight (no scaling).
    func ktRowHover() -> some View { modifier(KTRowHover()) }
}

struct KTRowHover: ViewModifier {
    @State private var on = false
    func body(content: Content) -> some View {
        content
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(on ? 0.045 : 0)))
            .onHover { h in withAnimation(.easeOut(duration: 0.12)) { on = h } }
    }
}

// MARK: - Building blocks

/// "KURGU ÖNBELLEKLERİ" style secondary section header with optional trailing accessory.
struct KTSectionHeader<Trailing: View>: View {
    var title: String
    @ViewBuilder var trailing: () -> Trailing
    init(_ title: String, @ViewBuilder trailing: @escaping () -> Trailing = { EmptyView() }) {
        self.title = title; self.trailing = trailing
    }
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title.uppercased(with: Locale(identifier: "tr_TR")))
                .font(.ktSection).tracking(0.6).foregroundStyle(.secondary)
            Spacer()
            trailing()
        }
    }
}

/// Page header: big title + secondary subtitle + trailing actions. Used at the top of every pane.
struct KTPageHeader<Actions: View>: View {
    var title: String
    var subtitle: String?
    var symbol: String?
    var tint: Color = .accentColor
    @ViewBuilder var actions: () -> Actions
    init(_ title: String, subtitle: String? = nil, symbol: String? = nil, tint: Color = .accentColor,
         @ViewBuilder actions: @escaping () -> Actions = { EmptyView() }) {
        self.title = title; self.subtitle = subtitle; self.symbol = symbol; self.tint = tint; self.actions = actions
    }
    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            if let symbol { KTSymbolTile(systemName: symbol, color: tint, size: 40) }
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.ktPageTitle)
                if let subtitle { Text(subtitle).font(.callout).foregroundStyle(.secondary).lineLimit(2) }
            }
            Spacer(minLength: 12)
            actions()
        }
    }
}

/// System-Settings-style rounded symbol tile (subtle top-light gradient).
struct KTSymbolTile: View {
    var systemName: String
    var color: Color
    var size: CGFloat = 22
    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: size * 0.5, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(
                RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                    .fill(LinearGradient(colors: [color.opacity(0.92), color], startPoint: .top, endPoint: .bottom))
            )
            .overlay(RoundedRectangle(cornerRadius: size * 0.26, style: .continuous).strokeBorder(.white.opacity(0.12), lineWidth: 0.5))
    }
}

/// Labeled metric: small secondary label above a large light number.
struct KTMetric: View {
    var label: String
    var value: String
    var caption: String? = nil
    var size: CGFloat = 28
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.ktDisplay(size, weight: .regular)).contentTransition(.numericText()).lineLimit(1).minimumScaleFactor(0.6)
            if let caption { Text(caption).font(.caption).foregroundStyle(.tertiary) }
        }
    }
}

// MARK: - Storage bar (System Settings › Storage style)

struct KTStorageSegment: Identifiable, Equatable {
    var id: String
    var label: String
    var bytes: Int64
    var color: Color
}

/// Segmented capacity bar + legend. `total` = disk capacity. Remaining space is drawn as free.
struct KTStorageBar: View {
    var segments: [KTStorageSegment]
    var total: Int64
    var height: CGFloat = 22
    var showLegend = true
    @State private var hovered: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            GeometryReader { g in
                HStack(spacing: 1.5) {
                    ForEach(segments) { s in
                        let w = max(3, g.size.width * CGFloat(Double(s.bytes) / Double(max(total, 1))))
                        Rectangle().fill(s.color)
                            .frame(width: w)
                            .opacity(hovered == nil || hovered == s.id ? 1 : 0.35)
                            .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hovered = h ? s.id : nil } }
                            .help("\(s.label): \(s.bytes.formattedBytes)")
                    }
                    Rectangle().fill(KTTheme.freeSpace)
                }
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .frame(height: height)
            .animation(KTTheme.motion, value: segments)

            if showLegend {
                HStack(spacing: 18) {
                    ForEach(segments) { s in
                        HStack(spacing: 6) {
                            Circle().fill(s.color).frame(width: 8, height: 8)
                            Text(s.label).font(.caption).foregroundStyle(.secondary)
                        }
                        .opacity(hovered == nil || hovered == s.id ? 1 : 0.45)
                    }
                    HStack(spacing: 6) {
                        Circle().fill(KTTheme.freeSpace).overlay(Circle().strokeBorder(KTTheme.hairline, lineWidth: 0.5)).frame(width: 8, height: 8)
                        Text("Boş").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}

// MARK: - Legacy-compatible components (restyled; prefer native controls in new code)

/// Thin capacity bar. Turns orange > 80%, red > 90%.
struct KTUsageBar: View {
    var fraction: Double
    var height: CGFloat = 6
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(KTTheme.freeSpace)
                Capsule().fill(KTUsageBar.color(for: fraction))
                    .frame(width: max(height, g.size.width * CGFloat(min(max(fraction, 0), 1))))
            }
        }
        .frame(height: height)
        .animation(KTTheme.motion, value: fraction)
    }
    static func color(for f: Double) -> Color { f > 0.9 ? KTTheme.danger : (f > 0.8 ? KTTheme.warning : .accentColor) }
}

/// Thin ring gauge.
struct KTRingGauge: View {
    var fraction: Double
    var lineWidth: CGFloat = 8
    var body: some View {
        ZStack {
            Circle().stroke(KTTheme.freeSpace, lineWidth: lineWidth)
            Circle().trim(from: 0, to: CGFloat(min(max(fraction, 0), 1)))
                .stroke(KTUsageBar.color(for: fraction), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .padding(lineWidth / 2)
        .animation(KTTheme.motion, value: fraction)
    }
}

/// Native-looking checkbox with mixed state support (for custom rows / tri-state headers).
struct KTCheckbox: View {
    var isOn: Bool
    var mixed: Bool = false
    var tint: Color = .accentColor
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            ZStack {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(isOn || mixed ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(Color(nsColor: .controlBackgroundColor)))
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .strokeBorder(isOn || mixed ? Color.clear : Color.primary.opacity(0.25), lineWidth: 0.75)
                Image(systemName: mixed ? "minus" : "checkmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.white)
                    .opacity(isOn || mixed ? 1 : 0)
            }
            .frame(width: 14, height: 14)
            .contentShape(Rectangle().inset(by: -4))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isOn ? "Seçildi" : "Seçilmedi")
    }
}

/// Monospaced size label.
struct KTSizeBadge: View {
    var bytes: Int64
    var tint: Color = .primary
    var body: some View {
        Text(bytes.formattedBytes)
            .font(.ktMono)
            .foregroundStyle(bytes == 0 ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.secondary))
            .contentTransition(.numericText())
    }
}

struct KTCautionBadge: View {
    var body: some View {
        Image(systemName: "exclamationmark.triangle.fill")
            .font(.system(size: 10))
            .foregroundStyle(KTTheme.warning)
            .help("Dikkat: bu kategori geri alınamayan veriler (geçmiş, çerez, otomatik kayıt) içerebilir.")
    }
}

/// Primary call-to-action: accent filled, 8pt radius, large control size feel.
struct KTPrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    var large = false
    var warm = false   // ignored (kept for source compatibility)
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: large ? 14 : 13, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, large ? 22 : 14)
            .padding(.vertical, large ? 9 : 6)
            .background(RoundedRectangle(cornerRadius: large ? 9 : 7, style: .continuous).fill(Color.accentColor))
            .overlay(RoundedRectangle(cornerRadius: large ? 9 : 7, style: .continuous).fill(.white.opacity(configuration.isPressed ? 0.12 : 0)))
            .opacity(isEnabled ? 1 : 0.4)
            .contentShape(Rectangle())
    }
}

/// Quiet secondary button.
struct KTSoftButtonStyle: ButtonStyle {
    var tint: Color = .primary
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(tint == .primary ? AnyShapeStyle(.primary) : AnyShapeStyle(tint))
            .padding(.horizontal, 12).padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary.opacity(configuration.isPressed ? 0.12 : 0.06)))
            .contentShape(Rectangle())
    }
}

enum KTHaptics {
    static func tap() { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
    static func success() { NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now) }
}

func ktRelativeDate(_ d: Date?) -> String {
    guard let d else { return "hiç" }
    let f = RelativeDateTimeFormatter()
    f.locale = Locale(identifier: "tr_TR")
    f.unitsStyle = .full
    return f.localizedString(for: d, relativeTo: Date())
}

extension CleanerGroup {
    /// SF Symbol for data glyphs (monochrome contexts).
    var symbol: String { icon }
}
