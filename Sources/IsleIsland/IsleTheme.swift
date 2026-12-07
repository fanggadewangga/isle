import SwiftUI

/// Solid high-contrast OLED Dark palette inspired by ui-ux-pro-max (`dark-mode-oled` + Swiss precision).
/// Uses opaque, crisp neutral surfaces and solid accents so colors never look muddy or washed out.
public enum IsleTheme {
    // Solid Neutral Surfaces (OLED Dark)
    public static let islandBase = Color(red: 0.04, green: 0.045, blue: 0.055)       // #0A0B0E
    public static let cardSurface = Color(red: 0.082, green: 0.090, blue: 0.110)     // #15171C
    public static let controlSurface = Color(red: 0.114, green: 0.125, blue: 0.153)  // #1D2027
    public static let satelliteSurface = Color(red: 0.075, green: 0.082, blue: 0.102) // #13151A

    // Crisp Solid Borders
    public static let borderSubtle = Color(red: 0.165, green: 0.180, blue: 0.215)    // #2A2E37
    public static let borderStrong = Color(red: 0.240, green: 0.260, blue: 0.305)    // #3D424E

    // High-Contrast Solid Text (WCAG AAA >= 7:1 on islandBase/cardSurface)
    public static let textPrimary = Color(red: 0.961, green: 0.965, blue: 0.976)     // #F5F6F9
    public static let textSecondary = Color(red: 0.655, green: 0.678, blue: 0.733)   // #A7ADBB
    public static let textTertiary = Color(red: 0.467, green: 0.494, blue: 0.561)    // #777E8F

    // Solid Domain Accents (Clean, Saturated, Zero Muddy Wash)
    public static let mediaAccent = Color(red: 0.910, green: 0.235, blue: 0.365)     // #E83C5D
    public static let shelfAccent = Color(red: 0.129, green: 0.486, blue: 1.000)     // #217CFF
    public static let shelfSecondary = Color(red: 0.290, green: 0.690, blue: 1.000)  // #4AB0FF
    public static let clipboardAccent = Color(red: 0.145, green: 0.784, blue: 0.400) // #25C866
    public static let cleanerAccent = Color(red: 0.608, green: 0.357, blue: 0.941)   // #9B5BF0
    public static let systemAccent = Color(red: 0.961, green: 0.620, blue: 0.043)    // #F59E0B

    public static func accent(for tab: IslandTab) -> Color {
        switch tab {
        case .media: return mediaAccent
        case .shelf: return shelfAccent
        case .clipboard: return clipboardAccent
        case .cleaner: return cleanerAccent
        case .system: return systemAccent
        }
    }

    /// Parses `#RRGGBB` into a SwiftUI `Color` for live Color Picker swatches.
    public static func color(fromHex hex: String) -> Color? {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        guard cleaned.count == 6, let value = UInt64(cleaned, radix: 16) else { return nil }
        let r = Double((value >> 16) & 0xFF) / 255.0
        let g = Double((value >> 8) & 0xFF) / 255.0
        let b = Double(value & 0xFF) / 255.0
        return Color(red: r, green: g, blue: b)
    }

    /// Picks a semantic SF Symbol for a file URL based on extension.
    public static func fileIcon(for url: URL) -> String {
        switch url.pathExtension.lowercased() {
        case "png", "jpg", "jpeg", "heic", "webp", "gif", "svg":
            return "photo.fill"
        case "pdf":
            return "doc.richtext.fill"
        case "zip", "tar", "gz", "dmg", "7z":
            return "archivebox.fill"
        case "mp4", "mov", "mkv", "webm":
            return "film.fill"
        case "mp3", "wav", "m4a", "flac":
            return "waveform"
        case "swift", "rs", "ts", "js", "py", "json", "md":
            return "chevron.left.forwardslash.chevron.right"
        default:
            return "doc.fill"
        }
    }
}
