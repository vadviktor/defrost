import SwiftUI
import DefrostCore

struct BrowserView: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var viewModel: MainViewModel

    var body: some View {
        let palette = DefrostPalette(colorScheme: colorScheme)

        VStack(spacing: 10) {
            if let glacierMsg = viewModel.glacierInfoBannerMessage {
                HStack(spacing: 8) {
                    Image(systemName: "snowflake")
                        .foregroundStyle(palette.glacier)
                    Text(glacierMsg)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(palette.textPrimary)
                    Spacer()
                    Button("View Queue") {
                        viewModel.isTransfersSheetPresented = true
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(palette.glacierBg, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            HSplitView {
                localPane(palette: palette)
                    .frame(minWidth: 340)

                remotePane(palette: palette)
                    .frame(minWidth: 420)
            }
        }
    }

    // MARK: - Left Pane: Local Mac

    private func localPane(palette: DefrostPalette) -> some View {
        VStack(spacing: 0) {
            // Pane Header
            HStack(spacing: 8) {
                BreadcrumbBarView(
                    iconSystemName: "laptopcomputer",
                    segments: viewModel.localBreadcrumbs
                ) { segment in
                    Task { await viewModel.loadLocalDirectory(segment.targetPath) }
                }

                Spacer(minLength: 4)

                Text(viewModel.localSummary)
                    .font(.system(size: 11, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(palette.textSecondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(palette.surfaceSubtle.opacity(0.45))

            Divider().opacity(0.6)

            // Column Headers
            HStack {
                Text("Name")
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("Size")
                    .frame(width: 82, alignment: .trailing)
                Text("Modified")
                    .frame(width: 112, alignment: .trailing)
            }
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(palette.textSecondary)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)

            Divider().opacity(0.5)

            // Rows
            ScrollView {
                LazyVStack(spacing: 1) {
                    if viewModel.localDirectory != "/" {
                        Button {
                            Task { await viewModel.navigateLocalUp() }
                        } label: {
                            HStack {
                                Label("..", systemImage: "arrow.turn.up.left")
                                    .font(.system(size: 12.5, weight: .medium, design: .monospaced))
                                    .foregroundStyle(palette.textSecondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Text("—")
                                    .frame(width: 82, alignment: .trailing)
                                Text("—")
                                    .frame(width: 112, alignment: .trailing)
                            }
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(palette.textSecondary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }

                    ForEach(viewModel.localFiles) { file in
                        let isSelected = viewModel.selectedLocalFileId == file.id
                        HStack(spacing: 8) {
                            HStack(spacing: 7) {
                                Image(systemName: iconForFile(name: file.name, isDirectory: file.isDirectory))
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(file.isDirectory ? palette.primary : palette.textSecondary)
                                    .frame(width: 16)
                                Text(file.isDirectory ? "\(file.name)/" : file.name)
                                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                                    .foregroundStyle(palette.textPrimary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)

                            Text(file.isDirectory ? "—" : FormattingHelpers.formatBytes(file.sizeBytes))
                                .font(.system(size: 11.5, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(palette.textSecondary)
                                .frame(width: 82, alignment: .trailing)

                            Text(FormattingHelpers.formatRelativeTimestamp(file.lastModified))
                                .font(.system(size: 11.5, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(palette.textSecondary)
                                .frame(width: 112, alignment: .trailing)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            isSelected ? palette.rowSelected : Color.clear,
                            in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                        )
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) {
                            if file.isDirectory {
                                Task { await viewModel.loadLocalDirectory(file.fullPath) }
                            } else if viewModel.selectedBucket != nil {
                                viewModel.startUpload(localFile: file)
                            }
                        }
                        .onTapGesture {
                            viewModel.selectedLocalFileId = file.id
                        }
                        .contextMenu {
                            if file.isDirectory {
                                Button("Open Folder") {
                                    Task { await viewModel.loadLocalDirectory(file.fullPath) }
                                }
                            } else {
                                Button("Upload to Active S3 Bucket") {
                                    viewModel.startUpload(localFile: file)
                                }
                                .disabled(viewModel.selectedBucket == nil)
                            }
                            Button("Reveal in Finder") {
                                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: file.fullPath)])
                            }
                        }
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .background(palette.surfaceLowest, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(palette.borderSubtle, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: - Right Pane: Remote S3 Bucket

    private func remotePane(palette: DefrostPalette) -> some View {
        VStack(spacing: 0) {
            // Pane Header with S3 Breadcrumbs + Quick Filter Chips
            HStack(spacing: 8) {
                BreadcrumbBarView(
                    iconSystemName: "externaldrive.badge.icloud",
                    segments: viewModel.s3Breadcrumbs
                ) { segment in
                    if let bucket = viewModel.selectedBucket {
                        Task { await viewModel.selectBucket(bucket, prefix: segment.targetPath) }
                    }
                }

                Spacer(minLength: 4)

                HStack(spacing: 4) {
                    ForEach(RemoteQuickFilter.allCases) { filter in
                        let active = viewModel.remoteQuickFilter == filter
                        Button {
                            viewModel.remoteQuickFilter = filter
                        } label: {
                            Text(filter.rawValue)
                                .font(.system(size: 10.5, weight: .semibold, design: filter == .deepArchive ? .monospaced : .default))
                                .foregroundStyle(active ? Color.white : palette.textSecondary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3.5)
                                .background(
                                    active ? palette.accentBlue : palette.surfaceElevated,
                                    in: Capsule()
                                )
                                .overlay(Capsule().strokeBorder(active ? Color.clear : palette.borderSubtle, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(palette.surfaceSubtle.opacity(0.45))

            Divider().opacity(0.6)

            // Column Headers
            HStack {
                Text("Object Key")
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("Storage / Glacier")
                    .frame(width: 156, alignment: .leading)
                Text("Size")
                    .frame(width: 82, alignment: .trailing)
            }
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(palette.textSecondary)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)

            Divider().opacity(0.5)

            // Object List
            if viewModel.selectedBucket == nil {
                VStack(spacing: 10) {
                    Spacer()
                    Image(systemName: "externaldrive.badge.icloud")
                        .font(.system(size: 32))
                        .foregroundStyle(palette.textSecondary.opacity(0.6))
                    Text("No S3 Bucket Selected")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(palette.textPrimary)
                    Text("Select a bucket in the sidebar or configure your AWS profile in Settings (⌘,).")
                        .font(.system(size: 12))
                        .foregroundStyle(palette.textSecondary)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 1) {
                        if !viewModel.currentPrefix.isEmpty {
                            Button {
                                Task { await viewModel.navigateS3Up() }
                            } label: {
                                HStack {
                                    Label("..", systemImage: "arrow.turn.up.left")
                                        .font(.system(size: 12.5, weight: .medium, design: .monospaced))
                                        .foregroundStyle(palette.textSecondary)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    Text("—")
                                        .frame(width: 156, alignment: .leading)
                                    Text("—")
                                        .frame(width: 82, alignment: .trailing)
                                }
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundStyle(palette.textSecondary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }

                        ForEach(viewModel.filteredS3Objects) { obj in
                            let isSelected = viewModel.selectedS3ObjectId == obj.id
                            let tracked = viewModel.glacierRestores.first(where: { $0.bucketName == obj.bucketName && $0.objectKey == obj.key })

                            HStack(spacing: 8) {
                                HStack(spacing: 7) {
                                    Image(systemName: obj.isPrefix ? "folder.fill" : (obj.storageClass.requiresRestore ? "snowflake" : iconForFile(name: obj.displayName, isDirectory: false)))
                                        .font(.system(size: 12.5))
                                        .foregroundStyle(
                                            obj.isPrefix ? palette.primary : (obj.storageClass.requiresRestore ? palette.glacier : palette.textSecondary)
                                        )
                                        .frame(width: 16)
                                    Text(obj.displayName)
                                        .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                                        .foregroundStyle(palette.textPrimary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)

                                Group {
                                    if obj.isPrefix {
                                        StorageClassBadge(storageClass: .standard, isPrefix: true)
                                    } else {
                                        RestoreStatusBadge(
                                            storageClass: obj.storageClass,
                                            restoreInfo: obj.restoreInfo,
                                            expectedReadyAt: tracked?.effectiveExpectedReadyUtc
                                        )
                                    }
                                }
                                .frame(width: 156, alignment: .leading)

                                Text(obj.isPrefix ? "—" : FormattingHelpers.formatBytes(obj.sizeBytes))
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .monospacedDigit()
                                    .foregroundStyle(palette.textSecondary)
                                    .frame(width: 82, alignment: .trailing)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(
                                isSelected ? palette.rowSelected : Color.clear,
                                in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                            )
                            .contentShape(Rectangle())
                            .onTapGesture(count: 2) {
                                if obj.isPrefix, let bucket = viewModel.selectedBucket {
                                    Task { await viewModel.selectBucket(bucket, prefix: obj.key) }
                                } else if obj.canDownloadDirectly {
                                    viewModel.startDownload(remoteObject: obj)
                                } else if obj.canStartRestore {
                                    viewModel.restoreTargetObject = obj
                                }
                            }
                            .onTapGesture {
                                viewModel.selectedS3ObjectId = obj.id
                            }
                            .contextMenu {
                                if obj.isPrefix, let bucket = viewModel.selectedBucket {
                                    Button("Open Prefix") {
                                        Task { await viewModel.selectBucket(bucket, prefix: obj.key) }
                                    }
                                } else {
                                    if obj.canDownloadDirectly {
                                        Button("Download to Mac") {
                                            viewModel.startDownload(remoteObject: obj)
                                        }
                                    }
                                    if obj.canStartRestore {
                                        Button("Restore from Glacier…") {
                                            viewModel.restoreTargetObject = obj
                                        }
                                    }
                                    Button("Copy S3 URI") {
                                        NSPasteboard.general.clearContents()
                                        NSPasteboard.general.setString(obj.s3Uri, forType: .string)
                                    }
                                }
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .background(palette.surfaceLowest, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(palette.borderSubtle, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func iconForFile(name: String, isDirectory: Bool) -> String {
        if isDirectory { return "folder.fill" }
        let ext = (name as NSString).pathExtension.lowercased()
        switch ext {
        case "mov", "mp4", "mkv", "avi": return "film"
        case "wav", "mp3", "flac", "aac": return "waveform"
        case "zip", "tar", "gz", "zst", "bz2", "7z": return "archivebox"
        case "json", "yaml", "yml", "xml", "csv": return "curlybraces"
        case "png", "jpg", "jpeg", "webp", "heic": return "photo"
        case "md", "txt", "pdf", "log": return "doc.text"
        default: return "doc"
        }
    }
}
