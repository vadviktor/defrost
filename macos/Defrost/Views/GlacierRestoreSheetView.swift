import SwiftUI
import DefrostCore

struct GlacierRestoreSheetView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss

    let object: S3ObjectItem
    @ObservedObject var viewModel: MainViewModel

    @State private var selectedTier: GlacierRestoreTier = .standard
    @State private var retentionDays: Int = 7
    @State private var isSubmitting = false
    @State private var errorMessage: String?

    private let presets = [1, 7, 14, 30]

    private var tierOptions: [RestoreTierOption] {
        RestoreTierPolicy.tierOptions(for: object.storageClass)
    }

    private var estimatedCost: Decimal {
        RestoreTierPolicy.estimateRetrievalCostUsd(
            storageClass: object.storageClass,
            tier: selectedTier,
            sizeBytes: object.sizeBytes
        )
    }

    var body: some View {
        let palette = DefrostPalette(colorScheme: colorScheme)

        VStack(alignment: .leading, spacing: 16) {
            // Header
            HStack(spacing: 10) {
                Image(systemName: "snowflake")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(palette.glacier)
                    .frame(width: 34, height: 34)
                    .background(palette.glacierBg, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    Text("Restore from Glacier")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(palette.textPrimary)
                    Text("Initiate a temporary downloadable copy from Amazon S3.")
                        .font(.system(size: 12))
                        .foregroundStyle(palette.textSecondary)
                }

                Spacer()
                StorageClassBadge(storageClass: object.storageClass)
            }

            // Target Object Card
            HStack {
                Text(object.s3Uri)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                Text(FormattingHelpers.formatBytes(object.sizeBytes))
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(palette.textSecondary)
            }
            .padding(11)
            .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            // Retrieval Tier Selection
            VStack(alignment: .leading, spacing: 8) {
                Text("Retrieval Tier")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)

                ForEach(tierOptions) { option in
                    tierCard(option, palette: palette)
                }
            }

            // Temporary Copy Retention
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Temporary Copy Retention")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(palette.textPrimary)
                    Spacer()
                    Text("1–30 days")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(palette.textSecondary)
                }

                HStack(spacing: 10) {
                    Stepper(value: $retentionDays, in: RestoreTierPolicy.minRetentionDays...RestoreTierPolicy.maxRetentionDays) {
                        Text("\(retentionDays) \(retentionDays == 1 ? "day" : "days")")
                            .font(.system(size: 13, weight: .semibold, design: .monospaced))
                            .monospacedDigit()
                    }
                    .frame(width: 130)

                    Spacer()

                    HStack(spacing: 6) {
                        ForEach(presets, id: \.self) { days in
                            let active = retentionDays == days
                            Button("\(days)d") {
                                retentionDays = days
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(active ? Color.white : palette.textSecondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(active ? palette.accentBlue : palette.surfaceSubtle, in: Capsule())
                        }
                    }
                }
                .padding(11)
                .background(palette.surfaceLowest, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(palette.borderSubtle, lineWidth: 1))
            }

            // Cost Estimate Summary Bar
            HStack(spacing: 8) {
                Image(systemName: "info.circle")
                    .foregroundStyle(palette.primary)
                let chosenOption = tierOptions.first(where: { $0.tier == selectedTier })
                Text("\(selectedTier.awsTierName) (\(chosenOption?.windowLabel ?? "")) · Temporary copy kept for \(retentionDays) \(retentionDays == 1 ? "day" : "days")")
                    .font(.system(size: 12))
                    .foregroundStyle(palette.textPrimary)
                Spacer()
                Text(FormattingHelpers.formatUsdEstimate(estimatedCost))
                    .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(palette.primary)
            }
            .padding(11)
            .background(palette.accentBlue.opacity(palette.isDark ? 0.20 : 0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            if let errorMessage {
                Text(errorMessage)
                    .font(.system(size: 11.5))
                    .foregroundStyle(palette.error)
            }

            // Actions
            HStack {
                Spacer()
                Button("Cancel") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button {
                    submitRestore()
                } label: {
                    HStack(spacing: 6) {
                        if isSubmitting {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "snowflake")
                        }
                        Text("Start Glacier Restore")
                            .fontWeight(.semibold)
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(palette.accentBlue)
                .disabled(isSubmitting || !RestoreTierPolicy.isTierAllowed(storageClass: object.storageClass, tier: selectedTier))
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 540)
        .background(palette.canvas)
        .onAppear {
            retentionDays = min(max(viewModel.config.defaultRetentionDays, 1), 30)
            let preferred = viewModel.config.defaultGlacierTier
            if RestoreTierPolicy.isTierAllowed(storageClass: object.storageClass, tier: preferred) {
                selectedTier = preferred
            } else {
                selectedTier = .standard
            }
        }
    }

    private func tierCard(_ option: RestoreTierOption, palette: DefrostPalette) -> some View {
        let isSelected = selectedTier == option.tier && option.isSupported
        return Button {
            if option.isSupported {
                selectedTier = option.tier
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
                    .font(.system(size: 15))
                    .foregroundStyle(option.isSupported ? (isSelected ? palette.accentBlue : palette.textSecondary) : palette.textSecondary.opacity(0.4))

                VStack(alignment: .leading, spacing: 2) {
                    Text(option.title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(option.isSupported ? palette.textPrimary : palette.textSecondary)
                    Text(option.description)
                        .font(.system(size: 11.5))
                        .foregroundStyle(palette.textSecondary)
                }

                Spacer()

                if let price = option.pricePerGbUsd, option.isSupported {
                    let val = NSDecimalNumber(decimal: price).doubleValue
                    Text(val < 0.01 ? String(format: "$%.4f / GB", val) : String(format: "$%.2f / GB", val))
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(palette.primary)
                } else {
                    Text("N/A")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(palette.textSecondary.opacity(0.7))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
            }
            .padding(11)
            .background(
                isSelected ? palette.rowSelected : palette.surfaceLowest,
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(isSelected ? palette.accentBlue : palette.borderSubtle, lineWidth: isSelected ? 1.5 : 1)
            )
            .opacity(option.isSupported ? 1.0 : 0.55)
        }
        .buttonStyle(.plain)
        .disabled(!option.isSupported)
    }

    private func submitRestore() {
        isSubmitting = true
        errorMessage = nil
        Task {
            do {
                try await viewModel.startGlacierRestore(
                    object: object,
                    tier: selectedTier,
                    retentionDays: retentionDays
                )
                dismiss()
            } catch {
                errorMessage = SentryScrubber.scrub(error.localizedDescription)
                isSubmitting = false
            }
        }
    }
}
