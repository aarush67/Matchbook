//  The app's red, and the picture in the menu bar. The app's icon is AppIcon.icon.

import SwiftUI

nonisolated enum Ink {
    static let red = Color(.sRGB, red: 0.80, green: 0.20, blue: 0.16)
}

/// The menu bar's: a flap and four matches, which go down as the day does.
enum BarIcon {
    static func image(left: Double?) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: NSRect(x: 1.5, y: 1.5, width: 15, height: 5), xRadius: 1.6, yRadius: 1.6).fill()
            let standing = Int((max(0, min(1, left ?? 1)) * 4).rounded(.up))
            for i in 0..<4 {
                let x = 3.6 + CGFloat(i) * 3.6, burnt = i < 4 - standing
                NSBezierPath(rect: NSRect(x: x - 0.7, y: 7.2, width: 1.4, height: burnt ? 2 : 5.5)).fill()
                if !burnt { NSBezierPath(ovalIn: NSRect(x: x - 1.45, y: 11.6, width: 2.9, height: 4.4)).fill() }
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}
