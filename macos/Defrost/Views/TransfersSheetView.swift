import SwiftUI
import DefrostCore

private enum TransferModalFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case uploads = "Uploads"
    case downloads = "Downloads"
    case glacier = "Glacier"

    var id: String { rawValue }
}

struct TransfersSheetView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var viewModel: MainViewModel
    @State private var filter: TransferModalFilter = .all

    private var uploads: [TransferJob] { viewModel.transfers.filter { $0.direction == .upload } }
    private var downloads: [TransferJob] { viewModel.transfers.filter { $0.direction == .download } }

    var body: some View {
        let palette = DefrostPalette(colorScheme: colorScheme)

        VStack(spacing: 0) {
            // Header
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text("Transfers & Glacier Restores")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(palette.textPrimary)

                        Text("\(viewModel.transfers.count + viewModel.glacierRestores.count)")
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(palette.primary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(palette.surfaceSubtle, in: Capsule())
                    }

                    Text("\(uploads.count) upload(s) · \(downloads.count) download(s) · \(viewModel.glacierRestores.count) Glacier job(s)")
                        .font(.system(size: 11.5, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(palette.textSecondary)
                }

                Spacer()

                if viewModel.activeTransferCount > 0 {
                    Button {
                        viewModel.cancelAllTransfers()
                    } label: {
                        Label("Cancel All", systemImage: "xmark.circle")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(palette.error)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(palette.errorBg, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(16)

            // Filter Pills
            HStack(spacing: 6) {
                pill(.all, label: "All", palette: palette)
                pill(.uploads, label: "Uploads (\(uploads.count))", palette: palette)
                pill(.downloads, label: "Downloads (\(downloads.count))", palette: palette)
                pill(.glacier, label: "Glacier (\(viewModel.glacierRestores.count))", palette: palette)
                Spacer()
                Text("Aggregate speed: \(FormattingHelpers.formatSpeed(viewModel.aggregateSpeedBytesPerSec))")
                    .font(.system(size: 11.5, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(palette.textSecondary)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 12)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if filter == .all || filter == .uploads {
                        transferSection(
                            title: "File Upload Progress",
                            icon: "icloud.and.arrow.up",
                            jobs: uploads,
                            emptyText: "No uploads queued or completed in this session.",
                            palette: palette
                        )
                    }

                    if filter == .all || filter == .downloads {
                        transferSection(
                            title: "File Download Progress",
                            icon: "icloud.and.arrow.down",
                            jobs: downloads,
                            emptyText: "No downloads queued or completed in this session.",
                            palette: palette
                        )
                    }

                    if filter == .all || filter == .glacier {
                        glacierSection(palette: palette)
                    }
                }
                .padding(16)
            }

            Divider()

            // Footer
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "clock.arrow.2.circlepath")
                        .font(.system(size: 11))
                        .foregroundStyle(palette.textSecondary)
                    Text(viewModel.lastRestorePollLabel)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(palette.textSecondary)
                }

                Spacer()

                Button("Poll Glacier Now") {
                    Task { await viewModel.pollTrackedGlacierRestores() }
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)

                Button("Clear Completed") {
                    viewModel.clearCompletedTransfers()
                }
                .buttonStyle(.bordered)
                .disabled(viewModel.transfers.allSatisfy(\.isActive))

                Button("Done") {
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .tint(palette.accentBlue)
                .keyboardShortcut(.defaultAction)
            }
            .padding(14)
        }
        .frame(width: 780, height: 600)
        .background(palette.canvas)
    }

    private func pill(_ value: TransferModalFilter, label: String, palette: DefrostPalette) -> some View {
        let active = filter == value
        return Button {
            filter = value
        } label: {
            Text(label)
                .font(.system(size: 11.5, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(active ? Color.white : palette.textSecondary)
                .padding(.horizontal, 11)
                .padding(.vertical, 5)
                .background(active ? palette.accentBlue : palette.surfaceSubtle, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func transferSection(
        title: String,
        icon: String,
        jobs: [TransferJob],
        emptyText: String,
        palette: DefrostPalette
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(palette.textPrimary)

            if jobs.isEmpty {
                Text(emptyText)
                    .font(.system(size: 12))
                    .foregroundStyle(palette.textSecondary)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(palette.surfaceLowest, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(palette.borderSubtle, lineWidth: 1))
            } else {
                VStack(spacing: 8) {
                    ForEach(jobs) { job in
                        transferRow(job, palette: palette)
                    }
                }
            }
        }
    }

    private func transferRow(_ job: TransferJob, palette: DefrostPalette) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(job.fileName)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(palette.textPrimary)
                    let route = job.direction == .upload
                        ? "→ \(job.s3Uri)" + (job.multipartPartSizeMb.map { " · Multipart (\($0) MB parts)" } ?? "")
                        : "\(job.s3Uri) → \(job.localPath)"
                    Text(route)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(palette.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer()

                if job.isActive {
                    Text("\(job.progressPercent)%")
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(palette.primary)

                    Button {
                        viewModel.cancelTransfer(id: job.id)
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(palette.textSecondary)
                    }
                    .buttonStyle(.plain)
                    .help("Cancel Transfer")
                } else {
                    transferStatePill(job.state, palette: palette)
                }
            }

            if job.isActive {
                ProgressView(value: job.progressFraction)
                    .tint(palette.accentBlue)
                    .controlSize(.small)

                HStack {
                    Text("\(FormattingHelpers.formatBytes(job.transferredBytes)) of \(FormattingHelpers.formatBytes(job.totalBytes))")
                    Spacer()
                    let remaining = max(0, job.totalBytes - job.transferredBytes)
                    Text("\(FormattingHelpers.formatSpeed(job.speedBytesPerSecond)) · \(FormattingHelpers.formatEta(remainingBytes: remaining, bytesPerSecond: job.speedBytesPerSecond))")
                }
                .font(.system(size: 11, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(palette.textSecondary)
            } else if let err = job.errorMessage, job.state == .failed {
                Text(err)
                    .font(.system(size: 11))
                    .foregroundStyle(palette.error)
            }
        }
        .padding(12)
        .background(palette.surfaceLowest, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(palette.borderSubtle, lineWidth: 1))
    }

    private func transferStatePill(_ state: TransferState, palette: DefrostPalette) -> some View {
        let (label, fg, bg): (String, Color, Color) = {
            switch state {
            case .completed: return ("Completed", palette.success, palette.successBg)
            case .failed: return ("Failed", palette.error, palette.errorBg)
            case .cancelled: return ("Cancelled", palette.textSecondary, palette.surfaceSubtle)
            case .queued: return ("Queued", palette.primary, palette.surfaceSubtle)
            case .inProgress: return ("In Progress", palette.primary, palette.surfaceSubtle)
            }
        }()

        return Text(label)
            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
            .foregroundStyle(fg)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(bg, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }

    private func glacierSection(palette: DefrostPalette) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Deep Glacier Restoration Status", systemImage: "snowflake")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)
                Spacer()
                Text("\(viewModel.activeGlacierRestoreCount) restoring · \(viewModel.readyGlacierRestoreCount) ready to download")
                    .font(.system(size: 11.5, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(palette.textSecondary)
            }

            if viewModel.glacierRestores.isEmpty {
                Text("No tracked Glacier or Deep Archive restorations. Select an archived object and choose Restore from Glacier (⇧⌘R).")
                    .font(.system(size: 12))
                    .foregroundStyle(palette.textSecondary)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(palette.surfaceLowest, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(palette.borderSubtle, lineWidth: 1))
            } else {
                VStack(spacing: 0) {
                    HStack {
                        Text("Object Key").frame(maxWidth: .infinity, alignment: .leading)
                        Text("Tier & Retention").frame(width: 155, alignment: .leading)
                        Text("Status").frame(width: 155, alignment: .leading)
                        Text("Action").frame(width: 130, alignment: .trailing)
                    }
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(palette.textSecondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(palette.surfaceSubtle.opacity(0.5))

                    Divider()

                    ForEach(viewModel.glacierRestores) { job in
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(job.fileName)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(palette.textPrimary)
                                    .lineLimit(1)
                                Text("\(FormattingHelpers.formatBytes(job.sizeBytes)) · \(job.storageClass.awsCode)")
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .monospacedDigit()
                                    .foregroundStyle(palette.textSecondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)

                            VStack(alignment: .leading, spacing: 2) {
                                if job.isReady, let exp = job.restoreInfo.expiryDateUtc {
                                    Text("Expires \(FormattingHelpers.formatShortDate(exp))")
                                        .font(.system(size: 11, design: .monospaced))
                                        .monospacedDigit()
                                        .foregroundStyle(palette.textPrimary)
                                } else {
                                    Text("\(job.tier.awsTierName) · \(job.retentionDays)d copy")
                                        .font(.system(size: 11, design: .monospaced))
                                        .monospacedDigit()
                                        .foregroundStyle(palette.textPrimary)
                                    Text("Est. \(FormattingHelpers.formatExpectedAvailability(targetUtc: job.effectiveExpectedReadyUtc))")
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(palette.textSecondary)
                                }
                            }
                            .frame(width: 155, alignment: .leading)

                            RestoreStatusBadge(
                                storageClass: job.storageClass,
                                restoreInfo: job.restoreInfo,
                                expectedReadyAt: job.effectiveExpectedReadyUtc
                            )
                            .frame(width: 155, alignment: .leading)

                            HStack(spacing: 6) {
                                if job.isReady {
                                    Button("Download to Mac") {
                                        let obj = S3ObjectItem(
                                            bucketName: job.bucketName,
                                            key: job.objectKey,
                                            displayName: job.fileName,
                                            isPrefix: false,
                                            sizeBytes: job.sizeBytes,
                                            lastModified: nil,
                                            storageClass: job.storageClass,
                                            restoreInfo: job.restoreInfo
                                        )
                                        viewModel.startDownload(remoteObject: obj)
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .tint(palette.accentBlue)
                                    .controlSize(.small)
                                } else {
                                    Button("Refresh") {
                                        Task { await viewModel.pollSingleGlacierRestore(job) }
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                }

                                Button {
                                    viewModel.removeGlacierRestore(job)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 11))
                                        .foregroundStyle(palette.textSecondary)
                                }
                                .buttonStyle(.plain)
                                .help("Remove from tracking list")
                            }
                            .frame(width: 130, alignment: .trailing)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .overlay(alignment: .bottom) { Divider().opacity(0.4) }
                    }
                }
                .background(palette.surfaceLowest, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(palette.borderSubtle, lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
    }
}
