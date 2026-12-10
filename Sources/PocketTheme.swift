import AppKit
import SwiftUI

/// Explicit property-wrapper alias supports the CommandLineTools SDK without Xcode macro plugins.
typealias PocketState<Value> = SwiftUI.State<Value>

/// Pocket Green: bright green surfaces with dark ink; a darker text accent on light backgrounds.
/// Keep these values aligned with Assets/BrandPalette.json (verified by ThemeTests).
enum PocketTheme {
    static let vividNS = color(hex: 0x19D65D)
    static let onVividNS = color(hex: 0x06391C)
    static let accessibleNS = color(hex: 0x087B32)
    static let vivid = Color(nsColor: vividNS)
    static let onVivid = Color(nsColor: onVividNS)
    static let accent = Color(nsColor: NSColor(name: NSColor.Name("PocketGreenAccent")) { appearance in
        accent(for: appearance)
    })
    static let headerSurface = Color(nsColor: NSColor(name: NSColor.Name("PocketMintSurface")) { appearance in
        headerColor(for: appearance)
    })

    static func accent(for appearance: NSAppearance) -> NSColor {
        appearance.bestMatch(from: [.aqua,.darkAqua]) == .darkAqua ? vividNS : accessibleNS
    }

    static func headerColor(for appearance: NSAppearance) -> NSColor {
        color(hex: appearance.bestMatch(from: [.aqua,.darkAqua]) == .darkAqua ? 0x102D1B : 0xEAFBEF)
    }

    private static func color(hex: UInt32) -> NSColor {
        NSColor(srgbRed: Double((hex >> 16) & 255)/255,
                green: Double((hex >> 8) & 255)/255,
                blue: Double(hex & 255)/255, alpha: 1)
    }
}

/// macOS toolbar-style icon button: 28-point target, hover and pressed feedback, accent when active.
struct PocketToolbarButtonStyle: ButtonStyle {
    var active = false
    @Environment(\.isEnabled) private var isEnabled
    @PocketState private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .regular))
            .foregroundStyle(isEnabled ? (active ? PocketTheme.accent : Color.primary.opacity(0.8)) : Color.secondary.opacity(0.5))
            .frame(width: 28, height: 28)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(configuration.isPressed ? 0.14 : (hovering && isEnabled ? 0.07 : 0))))
            .contentShape(RoundedRectangle(cornerRadius: 6))
            .onHover { hovering = $0 }
    }
}

/// System Settings–style grouped section: a rounded content surface on the window background.
struct PocketSettingsGroup<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 8) { content }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Color.primary.opacity(0.06)))
    }
}

/// Settings section title, matching System Settings' sentence-case group headings.
struct PocketSectionHeader: View {
    let title: String
    init(_ title: String) { self.title = title }
    var body: some View { Text(title).font(.headline).accessibilityAddTraits(.isHeader) }
}

/// Left-aligned wrapping row (macOS 13 Layout), for short chips.
struct PocketFlowLayout: Layout {
    var spacing: CGFloat = 6
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        return CGSize(width: rows.map(\.width).max() ?? 0, height: rows.reduce(0) { $0 + $1.height } + spacing * CGFloat(max(rows.count - 1, 0)))
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.items {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }
    private func arrange(width: CGFloat, subviews: Subviews) -> [(items: [Int], width: CGFloat, height: CGFloat)] {
        var rows: [(items: [Int], width: CGFloat, height: CGFloat)] = []
        var current: (items: [Int], width: CGFloat, height: CGFloat) = ([], 0, 0)
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = current.items.isEmpty ? size.width : current.width + spacing + size.width
            if needed > width && !current.items.isEmpty { rows.append(current); current = ([index], size.width, size.height) }
            else { current = (current.items + [index], needed, max(current.height, size.height)) }
        }
        if !current.items.isEmpty { rows.append(current) }
        return rows
    }
}

/// Native prominent buttons desaturate in a non-key panel; keep copy actions green beside the browser.
struct PocketCopyButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11, weight: .medium))
            .padding(.horizontal, 8).padding(.vertical, 4)
            .foregroundStyle(isEnabled ? PocketTheme.onVivid : Color.secondary)
            .background(isEnabled ? PocketTheme.vivid.opacity(configuration.isPressed ? 0.8 : 1) : Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 5))
            .contentShape(RoundedRectangle(cornerRadius: 5))
    }
}
