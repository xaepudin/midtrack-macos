import AppKit
import MidtrackKit
import SwiftUI

/// Midtrack Studio color palette derived from `song-seeker` (Precision Audio Light & Signature Studio Dark).
/// Uses dynamic `NSColor` providers so every token automatically adapts to System, Light, and Dark appearances.
enum MidtrackTheme {
    private static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return nsColor(hex: isDark ? dark : light)
        })
    }

    private static func nsColor(hex: UInt32) -> NSColor {
        let r = CGFloat((hex >> 16) & 0xFF) / 255.0
        let g = CGFloat((hex >> 8) & 0xFF) / 255.0
        let b = CGFloat(hex & 0xFF) / 255.0
        return NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
    }

    // Primary signal teal (Light) / signal mint (Dark)
    static let primary = dynamic(light: 0x006B6E, dark: 0x6CE5D8)
    static let onPrimary = dynamic(light: 0xFFFFFF, dark: 0x003733)
    static let primaryContainer = dynamic(light: 0xCCF2F0, dark: 0x0E3D3B)
    static let onPrimaryContainer = dynamic(light: 0x002021, dark: 0xB2F5EC)

    // Secondary muted teal-slate
    static let secondary = dynamic(light: 0x446164, dark: 0x9FBEC1)
    static let secondaryContainer = dynamic(light: 0xDCECEF, dark: 0x20343D)

    // Warm amber playhead needle & A-B loop accent
    static let amber = dynamic(light: 0xD97706, dark: 0xFBA652)
    static let onAmber = dynamic(light: 0xFFFFFF, dark: 0x3D2000)
    static let amberContainer = dynamic(light: 0xFEF0D8, dark: 0x3D2812)
    static let onAmberContainer = dynamic(light: 0x3B1E00, dark: 0xFFDFBD)

    // Tonal surfaces
    static let canvas = dynamic(light: 0xF4F7F9, dark: 0x0B1117)
    static let card = dynamic(light: 0xFFFFFF, dark: 0x16212C)
    static let surfaceLow = dynamic(light: 0xEDF3F6, dark: 0x111922)
    static let surfaceHigh = dynamic(light: 0xE7EFF3, dark: 0x1F2D3B)
    static let surfaceHighest = dynamic(light: 0xDBE6EC, dark: 0x28394A)
    static let outlineVariant = dynamic(light: 0xD6E0E6, dark: 0x243444)

    // Typography
    static let onSurface = dynamic(light: 0x11181F, dark: 0xE7EEF4)
    static let onSurfaceVariant = dynamic(light: 0x51606D, dark: 0x8FA0B0)

    // Semantic status
    static let statusOn = dynamic(light: 0x1B7A4A, dark: 0x5DD39E)
    static let statusOnContainer = dynamic(light: 0xDCF5E7, dark: 0x133326)
    static let statusOff = dynamic(light: 0x6B7885, dark: 0x8A99A8)
    static let statusWarning = dynamic(light: 0xD97706, dark: 0xFBA652)
    static let statusWarningContainer = dynamic(light: 0xFEF0D8, dark: 0x3A2612)
    static let error = dynamic(light: 0xBA1A1A, dark: 0xFF8A80)
    static let errorContainer = dynamic(light: 0xFFE4E1, dark: 0x49181B)
}

@MainActor
enum AppearanceController {
    static func apply(_ mode: ThemeMode) {
        let app = NSApplication.shared
        switch mode {
        case .system:
            app.appearance = nil
        case .light:
            app.appearance = NSAppearance(named: .aqua)
        case .dark:
            app.appearance = NSAppearance(named: .darkAqua)
        }
    }
}
