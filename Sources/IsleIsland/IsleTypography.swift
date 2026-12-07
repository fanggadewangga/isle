import SwiftUI

/// Uniform macOS native SF Pro typography scale designed for zero wrapping in compact notch surfaces.
public enum IsleFont {
    public static let title: Font = .system(size: 13, weight: .semibold, design: .default)
    public static let body: Font = .system(size: 12, weight: .regular, design: .default)
    public static let bodyMedium: Font = .system(size: 12, weight: .medium, design: .default)
    public static let label: Font = .system(size: 11, weight: .medium, design: .default)
    public static let labelSemibold: Font = .system(size: 11, weight: .semibold, design: .default)
    public static let caption: Font = .system(size: 10.5, weight: .medium, design: .default)
    public static let captionBold: Font = .system(size: 10.5, weight: .semibold, design: .default)
    public static let micro: Font = .system(size: 9.5, weight: .semibold, design: .default)
    public static let metric: Font = .system(size: 14, weight: .semibold, design: .default).monospacedDigit()
    public static let valueMono: Font = .system(size: 11, weight: .medium, design: .default).monospacedDigit()
}
