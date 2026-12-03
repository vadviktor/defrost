import SwiftUI
import DefrostCore

struct MainContentView: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var viewModel: MainViewModel
    @ObservedObject var updaterService: SparkleUpdaterService

    var body: some View {
        let palette = DefrostPalette(colorScheme: colorScheme)

        ZStack {
            palette.canvas.ignoresSafeArea()

            VStack(spacing: 12) {
                topToolbar(palette: palette)

                HStack(spacing: 12) {
                    sidebar(palette: palette)
                        .frame(width: 228)

                    VStack(spacing: 10) {
                        if let err = viewModel.errorBannerMessage {
                            errorBanner(err, palette: palette)
                        }

                        if let notice = viewModel.transientNotice {
                            noticeBanner(notice, palette: palette)
                        }

                        Group {
                            switch viewModel.activeSection {
                            case .browser:
                                BrowserView(viewModel: viewModel)
                            case .search:
                                SearchView(viewModel: viewModel)
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                        bottomActivityDock(palette: palette)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
            }
        }
        .sheet(isPresented: $viewModel.isTransfersSheetPresented) {
            TransfersSheetView(viewModel: viewModel)
        }
        .sheet(isPresented: $viewModel.isSettingsSheetPresented) {
            SettingsView(viewModel: viewModel, updaterService: updaterService)
        }
        .sheet(item: $viewModel.restoreTargetObject) { target in
            GlacierRestoreSheetView(object: target, viewModel: viewModel)
        }
    }

    // MARK: - Top Capsule Toolbar

    private func topToolbar(palette: DefrostPalette) -> some View {
        HStack(spacing: 10) {
            // Left traffic-light spacing + App brand & active profile pill
            HStack(spacing: 8) {
                Image("DefrostIcon")
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 22, height: 22)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

                Text("Defrost")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)

                Button {
                    viewModel.isSettingsSheetPresented = true
                } label: {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(viewModel.errorBannerMessage == nil ? palette.success : palette.warning)
                            .frame(width: 6, height: 6)
                        Text(viewModel.activeProfileBadge)
                            .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(palette.textSecondary)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(palette.surfaceSubtle, in: Capsule())
                }
                .buttonStyle(.plain)
                .help("Configure AWS Profile & Credentials (⌘,)")
            }
            .padding(.leading, 72)

            Spacer(minLength: 8)

            // Primary Action Capsules (matching Stitch macOS toolbar)
            HStack(spacing: 6) {
                toolbarActionButton(
                    title: "Upload to Bucket",
                    systemImage: "icloud.and.arrow.up",
                    isPrimary: true,
                    disabled: viewModel.selectedLocalFile == nil || viewModel.selectedLocalFile?.isDirectory == true || viewModel.selectedBucket == nil,
                    palette: palette
                ) {
                    if let file = viewModel.selectedLocalFile {
                        viewModel.startUpload(localFile: file)
                    }
                }

                toolbarActionButton(
                    title: "Download to Mac",
                    systemImage: "icloud.and.arrow.down",
                    isPrimary: false,
                    disabled: viewModel.selectedS3Object == nil || viewModel.selectedS3Object?.isPrefix == true,
                    palette: palette
                ) {
                    if let obj = viewModel.selectedS3Object {
                        viewModel.startDownload(remoteObject: obj)
                    }
                }

                toolbarActionButton(
                    title: "Restore from Glacier",
                    systemImage: "snowflake",
                    isPrimary: false,
                    disabled: viewModel.selectedS3Object?.canStartRestore != true,
                    palette: palette
                ) {
                    if let obj = viewModel.selectedS3Object {
                        viewModel.restoreTargetObject = obj
                    }
                }

                Button {
                    Task {
                        await viewModel.loadLocalDirectory(viewModel.localDirectory)
                        await viewModel.refreshCurrentBucket()
                    }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(palette.textPrimary)
                        .frame(width: 30, height: 28)
                        .background(palette.surfaceElevated, in: Capsule())
                        .overlay(Capsule().strokeBorder(palette.borderSubtle, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .help("Refresh Local & Remote Panes (⌘R)")
            }

            Spacer(minLength: 8)

            // Search pill + Theme toggle + Settings
            HStack(spacing: 6) {
                Button {
                    viewModel.activeSection = .search
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 11.5, weight: .medium))
                        Text("Search")
                            .font(.system(size: 12, weight: .medium))
                        Text("⌘F")
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                    }
                    .foregroundStyle(viewModel.activeSection == .search ? palette.primary : palette.textSecondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(palette.surfaceElevated, in: Capsule())
                    .overlay(
                        Capsule().strokeBorder(
                            viewModel.activeSection == .search ? palette.accentBlue.opacity(0.6) : palette.borderSubtle,
                            lineWidth: 1
                        )
                    )
                }
                .buttonStyle(.plain)

                Button {
                    viewModel.toggleLightDarkTheme(currentScheme: colorScheme)
                } label: {
                    Image(systemName: colorScheme == .dark ? "sun.max.fill" : "moon.fill")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(palette.textSecondary)
                        .frame(width: 28, height: 28)
                        .background(palette.surfaceElevated, in: Circle())
                        .overlay(Circle().strokeBorder(palette.borderSubtle, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .help("Toggle Light / Dark Theme")

                Button {
                    viewModel.isSettingsSheetPresented = true
                } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(palette.textSecondary)
                        .frame(width: 28, height: 28)
                        .background(palette.surfaceElevated, in: Circle())
                        .overlay(Circle().strokeBorder(palette.borderSubtle, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .help("Settings & Updates (⌘,)")
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 2)
    }

    private func toolbarActionButton(
        title: String,
        systemImage: String,
        isPrimary: Bool,
        disabled: Bool,
        palette: DefrostPalette,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.system(size: 12, weight: .semibold))
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(isPrimary ? Color.white : palette.textPrimary)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(
                isPrimary ? AnyShapeStyle(palette.accentBlue) : AnyShapeStyle(palette.surfaceElevated),
                in: Capsule()
            )
            .overlay(
                Capsule().strokeBorder(isPrimary ? Color.clear : palette.borderSubtle, lineWidth: 1)
            )
            .opacity(disabled ? 0.45 : 1.0)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }

    // MARK: - Floating Liquid Glass Sidebar (228pt)

    private func sidebar(palette: DefrostPalette) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    // Profiles Section
                    VStack(alignment: .leading, spacing: 4) {
                        sidebarSectionHeader("Profiles", palette: palette)

                        if viewModel.discoveredProfiles.isEmpty {
                            Button {
                                viewModel.isSettingsSheetPresented = true
                            } label: {
                                Label(viewModel.activeProfileBadge, systemImage: "key.fill")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(palette.textPrimary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(palette.rowSelected, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        } else {
                            ForEach(viewModel.discoveredProfiles) { profile in
                                let isActive = viewModel.config.authSource == .profile
                                    && viewModel.config.activeProfileName.caseInsensitiveCompare(profile.name) == .orderedSame
                                Button {
                                    Task { await viewModel.switchProfile(profile) }
                                } label: {
                                    HStack(spacing: 8) {
                                        Image(systemName: "key.fill")
                                            .font(.system(size: 11))
                                            .foregroundStyle(isActive ? palette.primary : palette.textSecondary)
                                        Text(profile.name)
                                            .font(.system(size: 12, weight: isActive ? .semibold : .regular))
                                            .foregroundStyle(isActive ? palette.primary : palette.textPrimary)
                                            .lineLimit(1)
                                        Spacer()
                                        Text(profile.authKind)
                                            .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                                            .foregroundStyle(palette.textSecondary)
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(
                                        isActive ? palette.rowSelected : Color.clear,
                                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    // S3 Buckets Section
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            sidebarSectionHeader("S3 Buckets", palette: palette)
                            Spacer()
                            if viewModel.isBusy {
                                ProgressView()
                                    .controlSize(.mini)
                            }
                        }

                        Button {
                            viewModel.activeSection = .search
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "doc.text.magnifyingglass")
                                    .font(.system(size: 11.5))
                                Text("Search All Buckets")
                                    .font(.system(size: 12, weight: viewModel.activeSection == .search ? .semibold : .medium))
                                Spacer()
                            }
                            .foregroundStyle(viewModel.activeSection == .search ? palette.primary : palette.textPrimary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(
                                viewModel.activeSection == .search ? palette.rowSelected : Color.clear,
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                            )
                        }
                        .buttonStyle(.plain)

                        if viewModel.buckets.isEmpty {
                            Text("No buckets loaded")
                                .font(.system(size: 11.5))
                                .foregroundStyle(palette.textSecondary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                        } else {
                            ForEach(viewModel.buckets) { bucket in
                                let isSelected = viewModel.activeSection == .browser && viewModel.selectedBucket?.name == bucket.name
                                Button {
                                    Task { await viewModel.selectBucket(bucket) }
                                } label: {
                                    HStack(spacing: 8) {
                                        Image(systemName: "externaldrive.connected.to.line.below")
                                            .font(.system(size: 11))
                                            .foregroundStyle(isSelected ? palette.primary : palette.textSecondary)
                                        Text(bucket.name)
                                            .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                                            .foregroundStyle(isSelected ? palette.primary : palette.textPrimary)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                        Spacer()
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(
                                        isSelected ? palette.rowSelected : Color.clear,
                                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    // Activity Section
                    VStack(alignment: .leading, spacing: 4) {
                        sidebarSectionHeader("Activity", palette: palette)

                        Button {
                            viewModel.isTransfersSheetPresented = true
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "snowflake")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(palette.glacier)
                                Text("Glacier Restores")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(palette.textPrimary)
                                Spacer()
                                countBadge(viewModel.trackedGlacierCount, tint: palette.warning, bg: palette.warningBg)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                        }
                        .buttonStyle(.plain)

                        Button {
                            viewModel.isTransfersSheetPresented = true
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "arrow.up.arrow.down")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(palette.primary)
                                Text("Transfer Queue")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(palette.textPrimary)
                                Spacer()
                                countBadge(viewModel.activeTransferCount, tint: palette.primary, bg: palette.surfaceSubtle)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 4)
            }

            Divider().opacity(0.5)

            // Bucket / Index Footer Card (matching Stitch sidebar bottom metadata)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Bucket Region")
                        .font(.system(size: 10.5))
                        .foregroundStyle(palette.textSecondary)
                    Spacer()
                    Text(viewModel.bucketRegionLabel)
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(palette.textPrimary)
                }
                HStack {
                    Text("Objects")
                        .font(.system(size: 10.5))
                        .foregroundStyle(palette.textSecondary)
                    Spacer()
                    Text(viewModel.bucketObjectsLabel)
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(palette.textPrimary)
                }
                HStack {
                    Text("Local Index")
                        .font(.system(size: 10.5))
                        .foregroundStyle(palette.textSecondary)
                    Spacer()
                    Text(viewModel.indexSidebarAgeText)
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(palette.textSecondary)
                }
            }
            .padding(10)
            .background(palette.surfaceSubtle.opacity(0.6), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .padding(12)
        .defrostGlassPanel(cornerRadius: 16)
    }

    private func sidebarSectionHeader(_ title: String, palette: DefrostPalette) -> some View {
        Text(title.uppercased())
            .font(.system(size: 10, weight: .semibold))
            .tracking(0.6)
            .foregroundStyle(palette.textSecondary)
            .padding(.horizontal, 10)
            .padding(.bottom, 2)
    }

    private func countBadge(_ count: Int, tint: Color, bg: Color) -> some View {
        Text("\(count)")
            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
            .monospacedDigit()
            .foregroundStyle(tint)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(bg, in: Capsule())
    }

    // MARK: - Banners

    private func errorBanner(_ message: String, palette: DefrostPalette) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(palette.error)
            Text(message)
                .font(.system(size: 12))
                .foregroundStyle(palette.textPrimary)
                .lineLimit(2)
            Spacer()
            Button("Settings") {
                viewModel.isSettingsSheetPresented = true
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Button {
                viewModel.errorBannerMessage = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(palette.textSecondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(palette.errorBg, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(palette.error.opacity(0.3), lineWidth: 1))
    }

    private func noticeBanner(_ message: String, palette: DefrostPalette) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "info.circle.fill")
                .foregroundStyle(palette.primary)
            Text(message)
                .font(.system(size: 12))
                .foregroundStyle(palette.textPrimary)
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(palette.accentBlue.opacity(palette.isDark ? 0.22 : 0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    // MARK: - Bottom Activity Dock

    private func bottomActivityDock(palette: DefrostPalette) -> some View {
        Button {
            viewModel.isTransfersSheetPresented = true
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.up.arrow.down.circle.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(palette.primary)
                        Text("Active Transfers & Glacier Restores")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(palette.textPrimary)
                    }

                    Text(viewModel.footerTransferSummary)
                        .font(.system(size: 11.5, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(palette.textSecondary)

                    Spacer()

                    Text("⌘⇧U Upload · ⌘⇧D Download · ⇧⌘R Restore")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(palette.textSecondary.opacity(0.8))
                }

                // Inline quick cards for active transfer or glacier restore (matching Stitch)
                if !viewModel.transfers.filter(\.isActive).isEmpty || !viewModel.glacierRestores.isEmpty {
                    HStack(spacing: 10) {
                        if let active = viewModel.transfers.first(where: \.isActive) {
                            HStack(spacing: 8) {
                                Image(systemName: active.direction == .upload ? "icloud.and.arrow.up" : "icloud.and.arrow.down")
                                    .foregroundStyle(palette.primary)
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack {
                                        Text(active.fileName)
                                            .font(.system(size: 11.5, weight: .medium))
                                            .foregroundStyle(palette.textPrimary)
                                            .lineLimit(1)
                                        Spacer()
                                        Text("\(active.progressPercent)%")
                                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                            .monospacedDigit()
                                            .foregroundStyle(palette.primary)
                                    }
                                    ProgressView(value: active.progressFraction)
                                        .tint(palette.accentBlue)
                                        .controlSize(.small)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .frame(maxWidth: 320)
                            .background(palette.surfaceSubtle.opacity(0.7), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }

                        ForEach(viewModel.glacierRestores.prefix(2)) { restore in
                            HStack(spacing: 8) {
                                Image(systemName: restore.isReady ? "checkmark.circle.fill" : "hourglass")
                                    .foregroundStyle(restore.isReady ? palette.success : palette.warning)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(restore.fileName)
                                        .font(.system(size: 11.5, weight: .medium))
                                        .foregroundStyle(palette.textPrimary)
                                        .lineLimit(1)
                                    Text(
                                        restore.isReady
                                            ? "Ready · \(restore.restoreInfo.formatRemainingWindow()) remaining"
                                            : "\(restore.storageClass.awsCode) · Est. \(FormattingHelpers.formatCountdown(targetUtc: restore.effectiveExpectedReadyUtc))"
                                    )
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .monospacedDigit()
                                    .foregroundStyle(palette.textSecondary)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(palette.surfaceSubtle.opacity(0.7), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }

                        Spacer()
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(palette.surfaceLowest, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(palette.borderSubtle, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}
