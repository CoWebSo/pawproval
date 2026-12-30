import AppKit
import SwiftUI

/// GitHub's colours for light and dark mode.
enum Palette {
    static let text = dynamic(light: 0x1F2328, dark: 0xF0F6FC)
    static let secondaryText = dynamic(light: 0x59636E, dark: 0x9198A1)
    static let border = dynamic(light: 0xD1D9E0, dark: 0x3D444D)
    static let background = dynamic(light: 0xFFFFFF, dark: 0x0D1117)
    static let mutedBackground = dynamic(light: 0xF6F8FA, dark: 0x151B23)
    static let attention = dynamic(light: 0x9A6700, dark: 0xD29922)
    static let danger = dynamic(light: 0xD1242F, dark: 0xF85149)
    static let success = dynamic(light: 0x1A7F37, dark: 0x3FB950)
    static let button = dynamic(light: 0x1F883D, dark: 0x238636)

    private static func dynamic(light: Int, dark: Int) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return NSColor(hex: isDark ? dark : light)
        })
    }
}

private extension NSColor {
    convenience init(hex: Int) {
        self.init(
            srgbRed: CGFloat(hex >> 16 & 0xFF) / 255,
            green: CGFloat(hex >> 8 & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}

/// The icons in the panel are Octicons by GitHub Inc., see docs/OCTICONS-LICENSE.
@MainActor
enum Icon {
    static let clock = template(
        "M8 0a8 8 0 1 1 0 16A8 8 0 0 1 8 0ZM1.5 8a6.5 6.5 0 1 0 13 0 6.5 6.5 0 0 0-13 0Zm7-3.25v2.992l2.028.812a.75.75 0 0 1-.557 1.392l-2.5-1A.751.751 0 0 1 7 8.25v-3.5a.75.75 0 0 1 1.5 0Z",
        box: 16)
    static let alert = template(
        "M6.457 1.047c.659-1.234 2.427-1.234 3.086 0l6.082 11.378A1.75 1.75 0 0 1 14.082 15H1.918a1.75 1.75 0 0 1-1.543-2.575Zm1.763.707a.25.25 0 0 0-.44 0L1.698 13.132a.25.25 0 0 0 .22.368h12.164a.25.25 0 0 0 .22-.368Zm.53 3.996v2.5a.75.75 0 0 1-1.5 0v-2.5a.75.75 0 0 1 1.5 0ZM9 11a1 1 0 1 1-2 0 1 1 0 0 1 2 0Z",
        box: 16)
    static let check = template(
        "M0 8a8 8 0 1 1 16 0A8 8 0 0 1 0 8Zm1.5 0a6.5 6.5 0 1 0 13 0 6.5 6.5 0 0 0-13 0Zm10.28-1.72-4.5 4.5a.75.75 0 0 1-1.06 0l-2-2a.751.751 0 0 1 .018-1.042.751.751 0 0 1 1.042-.018l1.47 1.47 3.97-3.97a.751.751 0 0 1 1.042.018.751.751 0 0 1 .018 1.042Z",
        box: 16, size: 24)

    fileprivate static func template(_ path: String, box: Int, size: CGFloat = 16, opacity: Double = 1) -> NSImage {
        let svg = """
            <svg xmlns="http://www.w3.org/2000/svg" width="\(box)" height="\(box)" viewBox="0 0 \(box) \(box)">\
            <path fill-rule="evenodd" opacity="\(opacity)" d="\(path)"/></svg>
            """
        let image = NSImage(data: Data(svg.utf8)) ?? NSImage()
        image.size = NSSize(width: size, height: size)
        image.isTemplate = true
        return image
    }
}

/// The cat in the menu bar. The same drawings are in docs as SVG files.
@MainActor
enum CatIcon {
    static let awake = icon(eyes + slitPupils + paws)
    /// Looks at the number next to it.
    static let looking = icon(eyes + pupilsRight + paws)
    static let asleep = icon(closedEyes + paws, opacity: 0.6)
    static let updateAvailable = icon(eyes + pupilsDown + arrow)

    private static func icon(_ details: String, opacity: Double = 1) -> NSImage {
        Icon.template(door + knob + cat + nose + details, box: 32, size: 18, opacity: opacity)
    }

    private static let door = "M5.5 .5H26.5a1.5 1.5 0 0 1 1.5 1.5V29.6H30a.95.95 0 0 1 0 1.9H2a.95.95 0 0 1 0-1.9H4V2A1.5 1.5 0 0 1 5.5 .5Z"
    private static let knob = "M22.85 19.4a1.75 1.75 0 1 0 3.5 0a1.75 1.75 0 1 0 -3.5 0Z"
    private static let cat = """
        M14 10.6C14.9 10.6 15.6 10.4 16.1 10L18.3 6.5Q19.1 5.3 19.6 6.7L20.9 11.4C22 13.6 22 17.6 20.3 19.7C19.7 20.4 19.2 20.9 19.1 21.4\
        C21 23 22.2 24.8 22.4 26.6H24.3a1.5 1.5 0 0 1 0 3H5.6C5.6 26.4 6.7 23.4 8.9 21.4C8.8 20.9 8.3 20.4 7.7 19.7C6 17.6 6 13.6 7.1 11.4L8.4 6.7Q8.9 5.3 9.7 6.5L11.9 10C12.4 10.4 13.1 10.6 14 10.6Z
        """
    private static let nose = "M13.1 18.9h1.8l-.9 1.1Z"
    private static let paws = "M13.35 29.6V27a.65.65 0 0 1 1.3 0v2.6Z"
    private static let arrow = "M12.5 21.9h3v3.3h2.5l-4 4-4-4h2.5Z"
    private static let eyes = "M7.25 15.5a3.1 3.1 0 1 0 6.2 0a3.1 3.1 0 1 0 -6.2 0ZM14.55 15.5a3.1 3.1 0 1 0 6.2 0a3.1 3.1 0 1 0 -6.2 0Z"
    private static let closedEyes = "M7.25 14.9a3.1 3.1 0 0 0 6.2 0h-1.6a1.5 1.5 0 0 1 -3 0ZM14.55 14.9a3.1 3.1 0 0 0 6.2 0h-1.6a1.5 1.5 0 0 1 -3 0Z"
    private static let slitPupils = "M10.35 12.9Q12.65 15.5 10.35 18.1Q8.05 15.5 10.35 12.9ZM17.65 12.9Q19.95 15.5 17.65 18.1Q15.35 15.5 17.65 12.9Z"
    private static let pupilsRight = "M9.9 15.5a1.75 1.75 0 1 0 3.5 0a1.75 1.75 0 1 0 -3.5 0ZM17.2 15.5a1.75 1.75 0 1 0 3.5 0a1.75 1.75 0 1 0 -3.5 0Z"
    private static let pupilsDown = "M8.75 16.9a1.6 1.6 0 1 0 3.2 0a1.6 1.6 0 1 0 -3.2 0ZM16.05 16.9a1.6 1.6 0 1 0 3.2 0a1.6 1.6 0 1 0 -3.2 0Z"
}
