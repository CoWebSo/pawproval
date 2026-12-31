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

    private static func template(_ path: String, box: CGFloat, size: CGFloat = 16) -> NSImage {
        template(svg: #"<path fill-rule="evenodd" d="\#(path)"/>"#, viewBox: "0 0 \(box) \(box)", size: size)
    }

    fileprivate static func template(svg content: String, viewBox: String, size: CGFloat) -> NSImage {
        let svg = """
            <svg xmlns="http://www.w3.org/2000/svg" width="\(size)" height="\(size)" viewBox="\(viewBox)">\(content)</svg>
            """
        let image = NSImage(data: Data(svg.utf8)) ?? NSImage()
        image.size = NSSize(width: size, height: size)
        image.isTemplate = true
        return image
    }
}

/// The paw print in the menu bar. The same drawings are in docs as SVG files.
@MainActor
enum PawIcon {
    static let idle = icon(path(toes + pad))
    /// The print as a stamp, next to the number of waiting runs.
    static let waiting = icon(path(stamp), viewBox: "0 0 18 18")
    static let updateAvailable = icon(path(toes + arrow))
    static let disconnected = icon("""
        <clipPath id="sides"><path d="\(besideSlash)"/></clipPath><g clip-path="url(#sides)" opacity=".55">\(path(toes + pad))</g>\
        <path stroke="#000" stroke-width="1.7" stroke-linecap="round" d="M1.6 16.8L15.8 1.2"/>
        """)

    private static func icon(_ content: String, viewBox: String = "-0.3 0 18 18") -> NSImage {
        Icon.template(svg: content, viewBox: viewBox, size: 18)
    }

    private static func path(_ data: String) -> String { #"<path fill-rule="evenodd" d="\#(data)"/>"# }

    private static let besideSlash = "M-1 16.4L14.8 -1H-1ZM2.6 19L19 .95V19Z"
    private static let toes = """
        M0.67 8.57C-0.11 7.26 0.05 5.74 1 5.19C1.94 4.64 3.32 5.28 4.08 6.59C4.86 7.9 4.7 9.42 3.76 9.97C2.81 10.53 1.43 9.88 0.67 8.57Z\
        M4.42 3.33C4.17 1.83 4.86 0.47 5.94 0.29C7.02 0.13 8.08 1.21 8.33 2.73C8.56 4.22 7.87 5.58 6.81 5.77C5.73 5.93 4.65 4.85 4.42 3.33Z\
        M9.07 2.73C9.32 1.21 10.38 0.13 11.46 0.29C12.54 0.47 13.23 1.83 12.98 3.33C12.75 4.85 11.67 5.93 10.59 5.77C9.53 5.58 8.84 4.22 9.07 2.73Z\
        M13.32 6.59C14.08 5.28 15.46 4.64 16.4 5.19C17.35 5.74 17.51 7.26 16.73 8.57C15.97 9.88 14.59 10.53 13.65 9.97C12.7 9.42 12.54 7.9 13.32 6.59Z
        """
    private static let pad = "M8.7 9.4C11.6 9.4 13.99 10.99 15.05 13.36C16.11 15.75 15.05 17.59 13.18 17.59C12.15 17.59 11.74 16.81 10.95 16.81C10.15 16.81 9.76 17.59 8.7 17.59C7.64 17.59 7.25 16.81 6.45 16.81C5.66 16.81 5.27 17.59 4.22 17.59C2.35 17.59 1.29 15.75 2.35 13.36C3.41 10.99 5.8 9.4 8.7 9.4Z"
    private static let arrow = "M6.89 8.3L10.51 8.3L10.51 13L13 13L8.7 17.7L4.4 13L6.89 13Z"
    private static let stamp = """
        M0 9C0 4.03 4.03 0 9 0C13.97 0 18 4.03 18 9C18 13.97 13.97 18 9 18C4.03 18 0 13.97 0 9Z\
        M3.05 10.06C2.27 9.22 2.15 8.09 2.76 7.54C3.36 6.99 4.47 7.24 5.23 8.08C6 8.92 6.12 10.06 5.52 10.61C4.91 11.16 3.81 10.9 3.05 10.06Z\
        M4.97 5.64C4.56 4.59 4.85 3.49 5.61 3.19C6.38 2.9 7.32 3.53 7.74 4.6C8.14 5.65 7.85 6.75 7.1 7.05C6.34 7.34 5.38 6.72 4.97 5.64Z\
        M8.28 4.48C8.23 3.33 8.83 2.38 9.65 2.33C10.47 2.29 11.18 3.18 11.23 4.31C11.3 5.46 10.68 6.42 9.86 6.47C9.06 6.5 8.34 5.61 8.28 4.48Z\
        M11.99 6.65C12.34 5.57 13.25 4.88 14.03 5.14C14.8 5.4 15.16 6.48 14.79 7.56C14.44 8.64 13.53 9.33 12.75 9.07C11.98 8.81 11.62 7.73 11.99 6.65Z\
        M9.05 9.42C11.17 8.97 13.16 9.76 14.31 11.33C15.45 12.91 14.96 14.42 13.6 14.71C12.84 14.87 12.42 14.36 11.85 14.49C11.26 14.61 11.09 15.24 10.32 15.41C9.55 15.57 9.14 15.06 8.55 15.19C7.98 15.31 7.81 15.94 7.04 16.11C5.68 16.4 4.62 15.21 5.02 13.3C5.42 11.4 6.93 9.87 9.05 9.42Z
        """
}
