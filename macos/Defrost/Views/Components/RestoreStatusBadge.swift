import SwiftUI
import DefrostCore

struct RestoreStatusBadge: View {
    @Environment(\.colorScheme) private var colorScheme
    let storageClass: S3StorageClass
    let restoreInfo: RestoreInfo
    var expectedReadyAt: Date? = nil

    var body: some View {
        let palette = DefrostPalette(colorScheme: colorScheme)

        switch restoreInfo.state {
        case .restoring:
            let countdown = expectedReadyAt.map { FormattingHelpers.formatCountdown(targetUtc: $0) }
            HStack(spacing: 4) {
                Image(systemName: "hourglass")
                    .font(.system(size: 10, weight: .semibold))
                Text(countdown.map { "Restoring · \($0)" } ?? "RESTORING")
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
            }
            .foregroundStyle(palette.warning)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(palette.warningBg, in: RoundedRectangle(cornerRadius: 6, style: .continuous))

        case .ready:
            let remaining = restoreInfo.formatRemainingWindow()
            HStack(spacing: 4) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 10, weight: .semibold))
                Text(remaining.isEmpty ? "Restored · Ready" : "Restored · \(remaining)")
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
            }
            .foregroundStyle(palette.success)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(palette.successBg, in: RoundedRectangle(cornerRadius: 6, style: .continuous))

        case .frozen, .notArchived:
            StorageClassBadge(storageClass: storageClass)
        }
    }
}
