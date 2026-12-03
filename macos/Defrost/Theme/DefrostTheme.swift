import SwiftUI

/// macOS Tahoe Liquid Glass design tokens sourced from `docs/design-systems.md` and Stitch artboards.
struct DefrostPalette {
    let colorScheme: ColorScheme

    var isDark: Bool { colorScheme == .dark }

    var primary: Color {
        isDark ? Color(hex: 0xAAC7FF) : Color(hex: 0x004E9F)
    }

    var accentBlue: Color {
        Color(hex: 0x0066CC)
    }

    var canvas: Color {
        isDark ? Color(hex: 0x10131A) : Color(hex: 0xF4F5F9)
    }

    var surfaceLowest: Color {
        isDark ? Color(hex: 0x0B0E14) : Color(hex: 0xFFFFFF)
    }

    var surfaceElevated: Color {
        isDark ? Color(hex: 0x161B26) : Color(hex: 0xFFFFFF)
    }

    var surfaceSubtle: Color {
        isDark ? Color(hex: 0x1C2230) : Color(hex: 0xECEFF5)
    }

    var sidebarFill: Color {
        isDark ? Color(hex: 0x141822).opacity(0.84) : Color(hex: 0xFFFFFF).opacity(0.76)
    }

    var borderSubtle: Color {
        isDark ? Color.white.opacity(0.09) : Color.black.opacity(0.08)
    }

    var rowHover: Color {
        isDark ? Color.white.opacity(0.05) : Color.black.opacity(0.035)
    }

    var rowSelected: Color {
        isDark ? Color(hex: 0x0066CC).opacity(0.28) : Color(hex: 0x0066CC).opacity(0.11)
    }

    var textPrimary: Color {
        isDark ? Color(hex: 0xEEF2FA) : Color(hex: 0x141821)
    }

    var textSecondary: Color {
        isDark ? Color(hex: 0x99A3B8) : Color(hex: 0x5A6478)
    }

    // Semantic colors from Stitch spec
    var success: Color {
        isDark ? Color(hex: 0x67D68B) : Color(hex: 0x1B6E3A)
    }

    var successBg: Color {
        isDark ? Color(hex: 0x1B6E3A).opacity(0.28) : Color(hex: 0x1B6E3A).opacity(0.11)
    }

    var warning: Color {
        isDark ? Color(hex: 0xFFB68A) : Color(hex: 0xA14000)
    }

    var warningBg: Color {
        isDark ? Color(hex: 0xA14000).opacity(0.30) : Color(hex: 0xA14000).opacity(0.12)
    }

    var glacier: Color {
        isDark ? Color(hex: 0x76D4F5) : Color(hex: 0x00688B)
    }

    var glacierBg: Color {
        isDark ? Color(hex: 0x00688B).opacity(0.30) : Color(hex: 0x00688B).opacity(0.11)
    }

    var error: Color {
        isDark ? Color(hex: 0xFFB4AB) : Color(hex: 0xBA1A1A)
    }

    var errorBg: Color {
        isDark ? Color(hex: 0xBA1A1A).opacity(0.28) : Color(hex: 0xBA1A1A).opacity(0.10)
    }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }
}

/// Applies macOS Tahoe Liquid Glass when running on macOS 26+, falling back smoothly to translucent material on macOS 14–15.
struct LiquidGlassSurface: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    var cornerRadius: CGFloat = 16
    var isInteractive: Bool = false

    func body(content: Content) -> some View {
        let palette = DefrostPalette(colorScheme: colorScheme)
        if #available(macOS 26.0, *) {
            content
                .background(palette.sidebarFill, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .glassEffect(isInteractive ? .regular.interactive() : .regular, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        } else {
            content
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .background(palette.sidebarFill, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(palette.borderSubtle, lineWidth: 1)
                )
        }
    }
}

struct LiquidGlassCapsule: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let palette = DefrostPalette(colorScheme: colorScheme)
        if #available(macOS 26.0, *) {
            content
                .glassEffect(.regular.interactive(), in: Capsule())
        } else {
            content
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(palette.borderSubtle, lineWidth: 1))
        }
    }
}

extension View {
    func defrostGlassPanel(cornerRadius: CGFloat = 16, interactive: Bool = false) -> some View {
        modifier(LiquidGlassSurface(cornerRadius: cornerRadius, isInteractive: interactive))
    }

    func defrostGlassCapsule() -> some View {
        modifier(LiquidGlassCapsule())
    }
}
