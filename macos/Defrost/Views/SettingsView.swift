import SwiftUI
import DefrostCore

private enum SettingsCategory: String, CaseIterable, Identifiable {
    case awsCredentials = "AWS Credentials"
    case general = "General & Updates"
    case transfers = "Transfers & Bandwidth"
    case glacierDefaults = "Glacier Defaults"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .awsCredentials: return "key.fill"
        case .general: return "slider.horizontal.3"
        case .transfers: return "arrow.up.arrow.down"
        case .glacierDefaults: return "snowflake"
        }
    }
}

struct SettingsView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss

    @ObservedObject var viewModel: MainViewModel
    @ObservedObject var updaterService: SparkleUpdaterService

    @State private var selectedCategory: SettingsCategory = .awsCredentials
    @State private var draftConfig: AwsProfileConfig
    @State private var revealSecretKey = false

    init(viewModel: MainViewModel, updaterService: SparkleUpdaterService) {
        self.viewModel = viewModel
        self.updaterService = updaterService
        self._draftConfig = State(initialValue: viewModel.config)
    }

    var body: some View {
        let palette = DefrostPalette(colorScheme: colorScheme)

        HStack(spacing: 0) {
            // Settings Sidebar
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Image("DefrostIcon")
                        .resizable()
                        .frame(width: 24, height: 24)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Defrost Settings")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(palette.textPrimary)
                        Text("Active: \(viewModel.activeProfileBadge)")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(palette.textSecondary)
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.top, 6)

                VStack(spacing: 4) {
                    ForEach(SettingsCategory.allCases) { category in
                        let active = selectedCategory == category
                        Button {
                            selectedCategory = category
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: category.systemImage)
                                    .font(.system(size: 12))
                                    .frame(width: 16)
                                Text(category.rawValue)
                                    .font(.system(size: 12.5, weight: active ? .semibold : .medium))
                                Spacer()
                            }
                            .foregroundStyle(active ? palette.primary : palette.textPrimary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(
                                active ? palette.rowSelected : Color.clear,
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }

                Spacer()

                Text("Config: ~/.aws/credentials")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(palette.textSecondary)
                    .padding(.horizontal, 8)
            }
            .padding(12)
            .frame(width: 215)
            .background(palette.surfaceSubtle.opacity(0.55))

            Divider()

            // Detail Pane
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        switch selectedCategory {
                        case .awsCredentials:
                            awsCredentialsPane(palette: palette)
                        case .general:
                            generalAndUpdatesPane(palette: palette)
                        case .transfers:
                            transfersPane(palette: palette)
                        case .glacierDefaults:
                            glacierDefaultsPane(palette: palette)
                        }
                    }
                    .padding(20)
                }

                Divider()

                // Bottom Action Bar
                HStack(spacing: 10) {
                    if selectedCategory == .awsCredentials {
                        HStack(spacing: 6) {
                            if viewModel.isTestingCredentials {
                                ProgressView().controlSize(.small)
                            } else {
                                Image(systemName: viewModel.lastCredentialTestSucceeded ? "checkmark.shield.fill" : "shield")
                                    .foregroundStyle(viewModel.lastCredentialTestSucceeded ? palette.success : palette.textSecondary)
                            }
                            Text(viewModel.credentialStatusText)
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundStyle(viewModel.lastCredentialTestSucceeded ? palette.success : palette.textSecondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }

                    Spacer()

                    if selectedCategory == .awsCredentials {
                        Button("Test Connection") {
                            Task { _ = await viewModel.testCredentials(draftConfig) }
                        }
                        .disabled(viewModel.isTestingCredentials)
                    }

                    Button("Cancel") {
                        dismiss()
                    }
                    .keyboardShortcut(.cancelAction)

                    Button("Save & Apply") {
                        Task {
                            await viewModel.saveSettings(draftConfig)
                            dismiss()
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(palette.accentBlue)
                    .keyboardShortcut(.defaultAction)
                }
                .padding(14)
            }
        }
        .frame(width: 820, height: 590)
        .background(palette.canvas)
    }

    // MARK: - AWS Credentials

    private func awsCredentialsPane(palette: DefrostPalette) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("AWS Authentication")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)
                Text("Connect using a named profile from your local AWS CLI configuration or enter explicit IAM access keys.")
                    .font(.system(size: 12))
                    .foregroundStyle(palette.textSecondary)
            }

            Picker("Authentication Source", selection: $draftConfig.authSource) {
                Text("AWS Profile").tag(AwsAuthSource.profile)
                Text("Explicit Access Keys").tag(AwsAuthSource.explicitKeys)
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            if draftConfig.authSource == .profile {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Shared Credentials Profile")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(palette.textPrimary)
                            Text("Reads ~/.aws/credentials and ~/.aws/config")
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundStyle(palette.textSecondary)
                        }
                        Spacer()
                        Button {
                            viewModel.reloadDiscoveredProfiles()
                        } label: {
                            Label("Reload Profiles", systemImage: "arrow.clockwise")
                                .font(.system(size: 11.5, weight: .medium))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }

                    if viewModel.discoveredProfiles.isEmpty {
                        Text("No profiles discovered in ~/.aws/config or ~/.aws/credentials. You can still type a profile name below or switch to Explicit Access Keys.")
                            .font(.system(size: 12))
                            .foregroundStyle(palette.textSecondary)
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(palette.surfaceLowest, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    } else {
                        VStack(spacing: 6) {
                            ForEach(viewModel.discoveredProfiles) { profile in
                                let selected = draftConfig.activeProfileName.caseInsensitiveCompare(profile.name) == .orderedSame
                                Button {
                                    draftConfig.activeProfileName = profile.name
                                    if let r = profile.region, !r.isEmpty {
                                        draftConfig.region = r
                                    }
                                } label: {
                                    HStack {
                                        Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                                            .foregroundStyle(selected ? palette.accentBlue : palette.textSecondary)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(profile.name)
                                                .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                                                .foregroundStyle(palette.textPrimary)
                                            Text("Authentication: \(profile.authKind)")
                                                .font(.system(size: 11))
                                                .foregroundStyle(palette.textSecondary)
                                        }
                                        Spacer()
                                        Text(profile.region ?? draftConfig.region)
                                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                            .foregroundStyle(palette.primary)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 3)
                                            .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                                    }
                                    .padding(10)
                                    .background(selected ? palette.rowSelected : palette.surfaceLowest, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .strokeBorder(selected ? palette.accentBlue : palette.borderSubtle, lineWidth: selected ? 1.5 : 1)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    HStack(spacing: 12) {
                        labeledField("Profile Name", palette: palette) {
                            TextField("default", text: $draftConfig.activeProfileName)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 12, design: .monospaced))
                        }
                        labeledField("Default Region", palette: palette) {
                            Picker("Region", selection: $draftConfig.region) {
                                ForEach(viewModel.commonAwsRegions, id: \.self) { region in
                                    Text(region).tag(region)
                                }
                            }
                            .labelsHidden()
                        }
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Explicit IAM Access Keys")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(palette.textPrimary)
                            Text("Stored securely in macOS Keychain when saved.")
                                .font(.system(size: 11.5))
                                .foregroundStyle(palette.textSecondary)
                        }
                        Spacer()
                        Label("Keychain Encrypted", systemImage: "lock.shield.fill")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(palette.success)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(palette.successBg, in: Capsule())
                    }

                    HStack(spacing: 12) {
                        labeledField("Access Key ID", palette: palette) {
                            TextField("AKIA…", text: $draftConfig.accessKeyId)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 12, design: .monospaced))
                        }

                        labeledField("Default Region", palette: palette) {
                            Picker("Region", selection: $draftConfig.region) {
                                ForEach(viewModel.commonAwsRegions, id: \.self) { region in
                                    Text(region).tag(region)
                                }
                            }
                            .labelsHidden()
                        }
                    }

                    labeledField("Secret Access Key", palette: palette) {
                        HStack {
                            if revealSecretKey {
                                TextField("Secret Access Key", text: $draftConfig.secretAccessKey)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 12, design: .monospaced))
                            } else {
                                SecureField("Secret Access Key", text: $draftConfig.secretAccessKey)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 12, design: .monospaced))
                            }
                            Button {
                                revealSecretKey.toggle()
                            } label: {
                                Image(systemName: revealSecretKey ? "eye.slash" : "eye")
                            }
                            .buttonStyle(.bordered)
                        }
                    }

                    labeledField("Session Token (Optional)", palette: palette) {
                        SecureField("Optional temporary STS session token", text: $draftConfig.sessionToken)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12, design: .monospaced))
                    }
                }
                .padding(14)
                .background(palette.surfaceLowest, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(palette.borderSubtle, lineWidth: 1))
            }

            labeledField("Custom S3 Endpoint URL (Optional — LocalStack / MinIO / R2)", palette: palette) {
                TextField("https://s3.us-west-2.amazonaws.com", text: $draftConfig.customServiceUrl)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12, design: .monospaced))
            }
        }
    }

    // MARK: - General & Sparkle Updates

    private func generalAndUpdatesPane(palette: DefrostPalette) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Appearance")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)

                Picker("Theme", selection: $draftConfig.appearance) {
                    ForEach(AppAppearancePreference.allCases, id: \.self) { pref in
                        Text(pref.displayName).tag(pref)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 320)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.surfaceLowest, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(palette.borderSubtle, lineWidth: 1))

            // Sparkle Auto-Update Card
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Software Updates (Sparkle)")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(palette.textPrimary)
                        Text("Signed locally on your Mac with EdDSA and distributed via GitHub Releases.")
                            .font(.system(size: 12))
                            .foregroundStyle(palette.textSecondary)
                    }
                    Spacer()
                    Text("v\(updaterService.currentVersionString) (\(updaterService.buildNumberString))")
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(palette.primary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(palette.surfaceSubtle, in: Capsule())
                }

                HStack(spacing: 8) {
                    Circle()
                        .fill(updaterService.isSparkleConfigured ? palette.success : palette.warning)
                        .frame(width: 8, height: 8)
                    Text(updaterService.statusSummary)
                        .font(.system(size: 12))
                        .foregroundStyle(palette.textPrimary)
                }

                if !updaterService.feedUrlString.isEmpty {
                    HStack {
                        Text("Appcast Feed:")
                            .font(.system(size: 11.5))
                            .foregroundStyle(palette.textSecondary)
                        Text(updaterService.feedUrlString)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(palette.textSecondary)
                            .textSelection(.enabled)
                    }
                }

                Toggle("Automatically check for updates in the background", isOn: $updaterService.automaticallyChecksForUpdates)
                    .disabled(!updaterService.isSparkleConfigured)

                HStack {
                    Button {
                        updaterService.checkForUpdates()
                    } label: {
                        Label("Check for Updates Now", systemImage: "arrow.down.circle")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(palette.accentBlue)
                    .disabled(!updaterService.canCheckForUpdates)

                    if let lastCheck = updaterService.lastUpdateCheckDate {
                        Text("Last checked: \(FormattingHelpers.formatAge(lastCheck))")
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(palette.textSecondary)
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.surfaceLowest, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(palette.borderSubtle, lineWidth: 1))
        }
    }

    // MARK: - Transfers & Bandwidth

    private func transfersPane(palette: DefrostPalette) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Transfers & Multipart Upload")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(palette.textPrimary)

            VStack(alignment: .leading, spacing: 12) {
                Stepper(value: $draftConfig.multipartPartSizeMb, in: 5...128, step: 8) {
                    HStack {
                        Text("Default Multipart Part Size")
                        Spacer()
                        Text("\(draftConfig.multipartPartSizeMb) MB")
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .monospacedDigit()
                    }
                }

                Stepper(value: $draftConfig.maxConcurrentTransfers, in: 1...8) {
                    HStack {
                        Text("Max Concurrent Transfers")
                        Spacer()
                        Text("\(draftConfig.maxConcurrentTransfers)")
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .monospacedDigit()
                    }
                }
            }
            .padding(14)
            .background(palette.surfaceLowest, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(palette.borderSubtle, lineWidth: 1))
        }
    }

    // MARK: - Glacier Defaults

    private func glacierDefaultsPane(palette: DefrostPalette) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Glacier & Deep Archive Defaults")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(palette.textPrimary)

            VStack(alignment: .leading, spacing: 12) {
                Picker("Default Retrieval Tier", selection: $draftConfig.defaultGlacierTier) {
                    Text("Standard (Balanced)").tag(GlacierRestoreTier.standard)
                    Text("Bulk (Lowest cost)").tag(GlacierRestoreTier.bulk)
                    Text("Expedited (Glacier Flexible only)").tag(GlacierRestoreTier.expedited)
                }

                Stepper(value: $draftConfig.defaultRetentionDays, in: 1...30) {
                    HStack {
                        Text("Default Temporary Copy Retention")
                        Spacer()
                        Text("\(draftConfig.defaultRetentionDays) days")
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .monospacedDigit()
                    }
                }

                Text("Note: Amazon S3 Glacier Deep Archive only supports Standard (12h) and Bulk (48h). Defrost automatically enforces this rule and falls back to Standard if Expedited is selected as default.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(palette.textSecondary)
            }
            .padding(14)
            .background(palette.surfaceLowest, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(palette.borderSubtle, lineWidth: 1))
        }
    }

    private func labeledField<Content: View>(
        _ title: String,
        palette: DefrostPalette,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(palette.textSecondary)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
