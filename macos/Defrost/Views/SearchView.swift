import SwiftUI
import DefrostCore

struct SearchView: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var viewModel: MainViewModel
    @FocusState private var isSearchFocused: Bool

    var body: some View {
        let palette = DefrostPalette(colorScheme: colorScheme)

        VStack(spacing: 10) {
            // Search & Filter Card
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(palette.primary)
                        TextField("Fuzzy search keys across all S3 buckets (e.g. cam raw mov, manifest)…", text: $viewModel.searchQuery)
                            .textFieldStyle(.plain)
                            .font(.system(size: 13))
                            .focused($isSearchFocused)

                        if !viewModel.searchQuery.isEmpty {
                            Button {
                                viewModel.searchQuery = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(palette.textSecondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                    Button {
                        Task { await viewModel.indexAllBuckets() }
                    } label: {
                        HStack(spacing: 6) {
                            if viewModel.isIndexing {
                                ProgressView().controlSize(.small)
                            } else {
                                Image(systemName: "arrow.triangle.2.circlepath")
                            }
                            Text(viewModel.isIndexing ? "Indexing…" : "Reindex All Buckets")
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(palette.accentBlue, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(viewModel.isIndexing)
                }

                // Filter Chips Row: Bucket Scope + Storage Class
                HStack(spacing: 12) {
                    // Storage Class Filter Pills
                    HStack(spacing: 6) {
                        filterPill("All (\(viewModel.allMatchesCount))", active: viewModel.activeSearchFilter == .all, palette: palette) {
                            viewModel.activeSearchFilter = .all
                        }
                        filterPill("DEEP_ARCHIVE (\(viewModel.deepArchiveMatchesCount))", active: viewModel.activeSearchFilter == .deepArchive, mono: true, palette: palette) {
                            viewModel.activeSearchFilter = .deepArchive
                        }
                        filterPill("Restored / Ready (\(viewModel.restoredReadyMatchesCount))", active: viewModel.activeSearchFilter == .restoredReady, palette: palette) {
                            viewModel.activeSearchFilter = .restoredReady
                        }
                        filterPill("STANDARD (\(viewModel.standardMatchesCount))", active: viewModel.activeSearchFilter == .standard, mono: true, palette: palette) {
                            viewModel.activeSearchFilter = .standard
                        }
                    }

                    Spacer()

                    // Bucket scope picker
                    Picker("Bucket", selection: $viewModel.searchBucketScope) {
                        Text("All Buckets").tag(String?.none)
                        ForEach(viewModel.buckets) { bucket in
                            Text(bucket.name).tag(Optional(bucket.name))
                        }
                    }
                    .labelsHidden()
                    .frame(width: 190)

                    if viewModel.activeSearchFilter != .all || viewModel.searchBucketScope != nil || !viewModel.searchQuery.isEmpty {
                        Button("Reset Filters") {
                            viewModel.searchQuery = ""
                            viewModel.activeSearchFilter = .all
                            viewModel.searchBucketScope = nil
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(palette.primary)
                    }
                }

                HStack {
                    Text(viewModel.searchMatchSummary)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(palette.textSecondary)
                    Spacer()
                    Text(viewModel.indexAgeLabel)
                        .font(.system(size: 11, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(palette.textSecondary)
                }
            }
            .padding(14)
            .background(palette.surfaceLowest, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(palette.borderSubtle, lineWidth: 1))

            // Results Table
            VStack(spacing: 0) {
                HStack {
                    Text("Key & Path Segment")
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text("Bucket")
                        .frame(width: 150, alignment: .leading)
                    Text("Storage / Glacier")
                        .frame(width: 156, alignment: .leading)
                    Text("Size")
                        .frame(width: 78, alignment: .trailing)
                    Text("Action")
                        .frame(width: 116, alignment: .trailing)
                }
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(palette.textSecondary)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(palette.surfaceSubtle.opacity(0.45))

                Divider().opacity(0.6)

                if viewModel.searchResults.isEmpty {
                    VStack(spacing: 8) {
                        Spacer()
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 28))
                            .foregroundStyle(palette.textSecondary.opacity(0.5))
                        Text("No matching objects")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(palette.textPrimary)
                        Text("Try adjusting your query or click Reindex All Buckets to refresh the local cache.")
                            .font(.system(size: 12))
                            .foregroundStyle(palette.textSecondary)
                        Spacer()
                    }
                    .frame(maxWidth: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 1) {
                            ForEach(viewModel.searchResults) { match in
                                let item = match.item
                                let tracked = viewModel.glacierRestores.first(where: { $0.bucketName == item.bucketName && $0.objectKey == item.key })

                                HStack(spacing: 8) {
                                    HighlightedTextView(
                                        text: item.key,
                                        matchIndices: match.keyMatchIndices,
                                        font: .system(size: 12, design: .monospaced)
                                    )
                                    .frame(maxWidth: .infinity, alignment: .leading)

                                    Text(item.bucketName)
                                        .font(.system(size: 11.5, design: .monospaced))
                                        .foregroundStyle(palette.textSecondary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                        .frame(width: 150, alignment: .leading)

                                    RestoreStatusBadge(
                                        storageClass: item.storageClass,
                                        restoreInfo: item.restoreInfo,
                                        expectedReadyAt: tracked?.effectiveExpectedReadyUtc
                                    )
                                    .frame(width: 156, alignment: .leading)

                                    Text(FormattingHelpers.formatBytes(item.sizeBytes))
                                        .font(.system(size: 11.5, design: .monospaced))
                                        .monospacedDigit()
                                        .foregroundStyle(palette.textSecondary)
                                        .frame(width: 78, alignment: .trailing)

                                    HStack(spacing: 6) {
                                        if item.canDownloadDirectly {
                                            Button("Download") {
                                                viewModel.startDownload(remoteObject: item)
                                            }
                                            .buttonStyle(.borderedProminent)
                                            .tint(palette.accentBlue)
                                            .controlSize(.small)
                                        } else if item.canStartRestore {
                                            Button("Restore") {
                                                viewModel.restoreTargetObject = item
                                            }
                                            .buttonStyle(.bordered)
                                            .controlSize(.small)
                                        } else {
                                            Text("Restoring")
                                                .font(.system(size: 11, design: .monospaced))
                                                .foregroundStyle(palette.warning)
                                        }
                                    }
                                    .frame(width: 116, alignment: .trailing)
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 7)
                                .background(palette.surfaceLowest)
                                .overlay(alignment: .bottom) {
                                    Divider().opacity(0.35)
                                }
                            }
                        }
                    }
                }
            }
            .background(palette.surfaceLowest, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(palette.borderSubtle, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .onAppear {
            isSearchFocused = true
        }
    }

    private func filterPill(
        _ title: String,
        active: Bool,
        mono: Bool = false,
        palette: DefrostPalette,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .semibold, design: mono ? .monospaced : .default))
                .monospacedDigit()
                .foregroundStyle(active ? Color.white : palette.textSecondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 4.5)
                .background(active ? palette.accentBlue : palette.surfaceSubtle, in: Capsule())
        }
        .buttonStyle(.plain)
    }
}
