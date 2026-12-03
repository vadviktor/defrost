import SwiftUI
import DefrostCore

struct StorageClassBadge: View {
    @Environment(\.colorScheme) private var colorScheme
    let storageClass: S3StorageClass
    var isPrefix: Bool = false

    var body: some View {
        let palette = DefrostPalette(colorScheme: colorScheme)
        if isPrefix {
            Text("PREFIX")
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(palette.textSecondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 2.5)
                .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        } else {
            let (fg, bg) = colors(palette: palette)
            HStack(spacing: 4) {
                if storageClass.requiresRestore {
                    Image(systemName: "snowflake")
                        .font(.system(size: 9.5, weight: .semibold))
                }
                Text(storageClass.awsCode)
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
            }
            .foregroundStyle(fg)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(bg, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
    }

    private func colors(palette: DefrostPalette) -> (Color, Color) {
        switch storageClass {
        case .deepArchive, .glacier:
            return (palette.glacier, palette.glacierBg)
        case .glacierIr:
            return (palette.primary, palette.accentBlue.opacity(palette.isDark ? 0.22 : 0.10))
        case .standard, .standardIa, .oneZoneIa, .intelligentTiering:
            return (palette.textSecondary, palette.surfaceSubtle)
        default:
            return (palette.textSecondary, palette.surfaceSubtle)
        }
    }
}
