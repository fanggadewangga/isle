import SwiftUI

/// Refined Apple Pro Dark / Liquid Glass color system for Isle.
/// Replaces generic neon colors with per-tab harmonious accents and high-contrast neutrals.
public enum IsleTheme {
    public static let textPrimary = Color(red: 0.96, green: 0.96, blue: 0.97)   // #F5F5F7
    public static let textSecondary = Color.white.opacity(0.58)
    public static let textTertiary = Color.white.opacity(0.36)

    public static let surfaceSubtle = Color.white.opacity(0.055)
    public static let surfaceElevated = Color.white.opacity(0.095)
    public static let borderSubtle = Color.white.opacity(0.09)
    public static let borderHighlight = Color.white.opacity(0.22)

    // Per-domain Apple-inspired accents
    public static let mediaAccent = Color(red: 1.00, green: 0.22, blue: 0.37)    // Rose Coral (#FF385F)
    public static let mediaSecondary = Color(red: 1.00, green: 0.44, blue: 0.34) // Warm Sunset

    public static let shelfAccent = Color(red: 0.04, green: 0.52, blue: 1.00)    // macOS Azure (#0A84FF)
    public static let shelfSecondary = Color(red: 0.35, green: 0.78, blue: 0.98) // AirDrop Sky

    public static let clipboardAccent = Color(red: 0.19, green: 0.82, blue: 0.35) // Mint Emerald (#30D158)
    public static let clipboardSecondary = Color(red: 0.25, green: 0.84, blue: 0.65)

    public static let cleanerAccent = Color(red: 0.75, green: 0.35, blue: 0.95)   // Violet (#BF5AF2)
    public static let cleanerSecondary = Color(red: 0.49, green: 0.48, blue: 1.00)

    public static let systemAccent = Color(red: 1.00, green: 0.62, blue: 0.04)    // Warm Amber (#FF9F0A)
    public static let systemSecondary = Color(red: 1.00, green: 0.84, blue: 0.04)

    public static func accent(for tab: IslandTab) -> Color {
        switch tab {
        case .media: return mediaAccent
        case .shelf: return shelfAccent
        case .clipboard: return clipboardAccent
        case .cleaner: return cleanerAccent
        case .system: return systemAccent
        }
    }

    public static func gradient(for tab: IslandTab) -> LinearGradient {
        let colors: [Color]
        switch tab {
        case .media: colors = [mediaAccent, mediaSecondary]
        case .shelf: colors = [shelfAccent, shelfSecondary]
        case .clipboard: colors = [clipboardAccent, clipboardSecondary]
        case .cleaner: colors = [cleanerAccent, cleanerSecondary]
        case .system: colors = [systemAccent, systemSecondary]
        }
        return LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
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
