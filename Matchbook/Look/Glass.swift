//  Glass that shows the desktop behind the panel, text colors that stay readable on it, and buttons.

import SwiftUI

private struct DesktopGlass: NSViewRepresentable {
    let radius: CGFloat
    func makeNSView(context: Context) -> NSGlassEffectView {
        let glass = NSGlassEffectView()
        glass.style = .regular
        glass.cornerRadius = radius
        return glass
    }
    func updateNSView(_ view: NSGlassEffectView, context: Context) {}
}

struct PanelGlass: View {
    static let radius: CGFloat = 28
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var solid

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
        ZStack {
            if solid { shape.fill(Color(nsColor: .windowBackgroundColor)) } else {
                DesktopGlass(radius: Self.radius)
                shape.fill(scheme == .dark ? Color.black.opacity(0.36) : Color.white.opacity(0.42))
            }
            if contrast == .increased { shape.strokeBorder(Color.primary.opacity(0.6)) } else if solid { shape.strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.5) }
        }
        .allowsHitTesting(false)
    }
}

extension Color {
    /// The system's grey is too faint over a bright desktop.
    static let quiet = Color(nsColor: NSColor(name: nil) { look in
        switch look.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua]) {
        case .darkAqua?: NSColor(white: 1, alpha: 0.74)
        case .accessibilityHighContrastDarkAqua?: NSColor(white: 1, alpha: 0.9)
        case .accessibilityHighContrastAqua?: NSColor(white: 0, alpha: 0.86)
        default: NSColor(white: 0, alpha: 0.68)
        }
    })
    static let low = Color(nsColor: NSColor(name: nil) { look in
        look.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? NSColor(srgbRed: 1, green: 0.62, blue: 0.57, alpha: 1) : NSColor(srgbRed: 0.70, green: 0.10, blue: 0.08, alpha: 1)
    })
}

struct FlatButton: ButtonStyle {
    var main = false
    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, main: main) }

    private struct Face: View {
        let configuration: Configuration
        let main: Bool
        @State private var hovering = false
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        var body: some View {
            configuration.label
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(main ? Color.white : .primary)
                .padding(.horizontal, 15)
                .frame(height: 34)
                .background(Capsule().fill(main ? Ink.red : Color.primary.opacity(hovering ? 0.17 : 0.1)))
                .overlay { if main, hovering { Capsule().fill(.white.opacity(0.1)) } }
                .contentShape(Capsule())
                .opacity(configuration.isPressed ? 0.75 : 1)
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
                .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
                .animation(.easeOut(duration: 0.12), value: hovering)
                .onHover { hovering = $0 }
        }
    }
}

struct IconButton: View {
    let symbol: String, name: String
    let action: () -> Void
    @State private var hovering = false
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 14, weight: .medium)).foregroundStyle(hovering ? Color.primary : .quiet)
                .frame(width: 30, height: 30)
                .background(Circle().fill(Color.primary.opacity(hovering ? 0.12 : 0)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain).onHover { hovering = $0 }.help(name).accessibilityLabel(name)
    }
}
