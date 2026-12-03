import SwiftUI
import DefrostCore

struct BreadcrumbBarView: View {
    @Environment(\.colorScheme) private var colorScheme
    let iconSystemName: String
    let segments: [BreadcrumbSegment]
    let onSelect: (BreadcrumbSegment) -> Void

    var body: some View {
        let palette = DefrostPalette(colorScheme: colorScheme)
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                Image(systemName: iconSystemName)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(palette.primary)
                    .padding(.trailing, 2)

                ForEach(Array(segments.enumerated()), id: \.element.id) { index, segment in
                    if index > 0 {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(palette.textSecondary.opacity(0.65))
                    }

                    Button {
                        onSelect(segment)
                    } label: {
                        Text(segment.label)
                            .font(.system(size: 12, weight: index == segments.count - 1 ? .semibold : .medium, design: .monospaced))
                            .foregroundStyle(index == segments.count - 1 ? palette.textPrimary : palette.textSecondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(
                                index == segments.count - 1 ? palette.surfaceSubtle : Color.clear,
                                in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 4)
        }
    }
}
