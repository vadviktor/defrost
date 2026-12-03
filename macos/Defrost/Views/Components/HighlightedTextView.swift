import SwiftUI

struct HighlightedTextView: View {
    @Environment(\.colorScheme) private var colorScheme
    let text: String
    let matchIndices: [Int]
    var font: Font = .system(size: 12.5, design: .monospaced)

    var body: some View {
        Text(attributedText)
            .font(font)
            .lineLimit(1)
            .truncationMode(.middle)
    }

    private var attributedText: AttributedString {
        let palette = DefrostPalette(colorScheme: colorScheme)
        var result = AttributedString(text)
        result.foregroundColor = palette.textPrimary
        guard !matchIndices.isEmpty else { return result }

        let indexSet = Set(matchIndices)
        let chars = Array(text)
        var current = result.startIndex

        for offset in 0..<chars.count {
            let next = result.index(afterCharacter: current)
            if indexSet.contains(offset) {
                result[current..<next].foregroundColor = palette.primary
                result[current..<next].backgroundColor = palette.accentBlue.opacity(palette.isDark ? 0.30 : 0.16)
                result[current..<next].inlinePresentationIntent = .stronglyEmphasized
            }
            current = next
        }
        return result
    }
}
