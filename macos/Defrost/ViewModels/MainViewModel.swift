import Foundation
import SwiftUI
import DefrostCore

enum MainNavigationSection: Hashable {
    case browser
    case search
}

enum RemoteQuickFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case deepArchive = "DEEP_ARCHIVE"
    case restoring = "Restoring"

    var id: String { rawValue }
}

@MainActor
final class MainViewModel: ObservableObject {
    let commonAwsRegions: [String] = [
        "us-west-2",
        "us-east-1",
        "us-east-2",
        "us-west-1",
        "eu-central-1",
        "eu-west-1",
        "eu-west-2",
        "ap-southeast-1",
        "ap-northeast-1"
    ]

    private let profileDiscovery: any AwsProfileDiscovering
    private let vault: any CredentialVaultStoring
    private let indexStore: any LocalIndexStoring
    private let s3Service: any S3ClientServicing
    private let localFs: LocalFileSystemService
    private let fuzzySearch: FuzzySearchEngine

    private var indexedObjects: [S3ObjectItem] = []
    private var activeTransferTasks: [UUID: Task<Void, Never>] = [:]
    private var glacierPollTask: Task<Void, Never>?

    // Navigation & Sheets
    @Published var activeSection: MainNavigationSection = .browser
    @Published var isTransfersSheetPresented = false
    @Published var isSettingsSheetPresented = false
    @Published var restoreTargetObject: S3ObjectItem?

    // Configuration & Profiles
    @Published var config: AwsProfileConfig
    @Published var discoveredProfiles: [AwsProfileEntry] = []
    @Published var activeProfileBadge: String = "default"
    @Published var preferredColorScheme: ColorScheme?

    // Local Mac Pane
    @Published var localDirectory: String = ""
    @Published var localBreadcrumbs: [BreadcrumbSegment] = []
    @Published var localFiles: [LocalFileItem] = []
    @Published var selectedLocalFileId: String?
    @Published var localSummary: String = "0 items"

    // Remote S3 Pane
    @Published var buckets: [S3BucketItem] = []
    @Published var selectedBucket: S3BucketItem?
    @Published var currentPrefix: String = ""
    @Published var s3Breadcrumbs: [BreadcrumbSegment] = []
    @Published var s3Objects: [S3ObjectItem] = []
    @Published var selectedS3ObjectId: String?
    @Published var remoteQuickFilter: RemoteQuickFilter = .all
    @Published var s3Summary: String = "No bucket selected"
    @Published var bucketRegionLabel: String = "—"
    @Published var bucketObjectsLabel: String = "—"

    // Transfers & Glacier Restores
    @Published var transfers: [TransferJob] = []
    @Published var glacierRestores: [GlacierRestoreJob] = []
    @Published var lastRestorePollUtc: Date?
    @Published var lastRestorePollLabel: String = "Auto-polling S3 RestoreObject status every 60s"

    // Search & Index State
    @Published var searchQuery: String = "" {
        didSet { runFuzzySearch() }
    }
    @Published var activeSearchFilter: SearchStorageFilter = .all {
        didSet { runFuzzySearch() }
    }
    @Published var searchBucketScope: String? {
        didSet { runFuzzySearch() }
    }
    @Published var searchResults: [FuzzySearchMatch] = []
    @Published var lastIndexedAtUtc: Date?
    @Published var indexedBucketCount: Int = 0
    @Published var indexedObjectCount: Int = 0
    @Published var allMatchesCount: Int = 0
    @Published var deepArchiveMatchesCount: Int = 0
    @Published var restoredReadyMatchesCount: Int = 0
    @Published var standardMatchesCount: Int = 0
    @Published var searchMatchSummary: String = "Click Reindex All Buckets to build your local search index."
    @Published var indexAgeLabel: String = "Not indexed yet"
    @Published var indexSidebarAgeText: String = "Not indexed"
    @Published var isIndexing: Bool = false

    // Status & Banners
    @Published var isBusy: Bool = false
    @Published var statusMessage: String = ""
    @Published var errorBannerMessage: String?
    @Published var glacierInfoBannerMessage: String?
    @Published var transientNotice: String?

    // Credential Testing
    @Published var isTestingCredentials: Bool = false
    @Published var lastCredentialTestSucceeded: Bool = false
    @Published var credentialStatusText: String = "Not tested yet"

    var credentialsFilePath: String { profileDiscovery.credentialsFilePath }

    var selectedLocalFile: LocalFileItem? {
        localFiles.first(where: { $0.id == selectedLocalFileId })
    }

    var selectedS3Object: S3ObjectItem? {
        s3Objects.first(where: { $0.id == selectedS3ObjectId })
    }

    var filteredS3Objects: [S3ObjectItem] {
        switch remoteQuickFilter {
        case .all:
            return s3Objects
        case .deepArchive:
            return s3Objects.filter { $0.isPrefix || $0.storageClass == .deepArchive || $0.storageClass == .glacier }
        case .restoring:
            return s3Objects.filter { $0.isPrefix || $0.restoreInfo.state == .restoring || $0.restoreInfo.state == .ready }
        }
    }

    var activeTransferCount: Int {
        transfers.filter(\.isActive).count
    }

    var activeGlacierRestoreCount: Int {
        glacierRestores.filter(\.isRestoring).count
    }

    var readyGlacierRestoreCount: Int {
        glacierRestores.filter(\.isReady).count
    }

    var trackedGlacierCount: Int {
        activeGlacierRestoreCount + readyGlacierRestoreCount
    }

    var aggregateSpeedBytesPerSec: Double {
        transfers.filter(\.isActive).reduce(0) { $0 + $1.speedBytesPerSecond }
    }

    var footerTransferSummary: String {
        if activeTransferCount == 0 && activeGlacierRestoreCount == 0 && readyGlacierRestoreCount == 0 {
            return "Idle · Ready for uploads, downloads, and Glacier restores"
        }
        var parts: [String] = []
        if activeTransferCount > 0 {
            parts.append("\(activeTransferCount) active transfer(s) · \(FormattingHelpers.formatSpeed(aggregateSpeedBytesPerSec))")
        }
        if activeGlacierRestoreCount > 0 {
            parts.append("\(activeGlacierRestoreCount) restoring")
        }
        if readyGlacierRestoreCount > 0 {
            parts.append("\(readyGlacierRestoreCount) ready to download")
        }
        return parts.joined(separator: " · ")
    }

    init(
        profileDiscovery: any AwsProfileDiscovering = AwsProfileDiscoveryService(),
        vault: any CredentialVaultStoring = KeychainCredentialVaultService(),
        indexStore: any LocalIndexStoring = LocalIndexStoreService(),
        s3Service: any S3ClientServicing = AwsS3ClientService(),
        localFs: LocalFileSystemService = LocalFileSystemService(),
        fuzzySearch: FuzzySearchEngine = FuzzySearchEngine()
    ) {
        self.profileDiscovery = profileDiscovery
        self.vault = vault
        self.indexStore = indexStore
        self.s3Service = s3Service
        self.localFs = localFs
        self.fuzzySearch = fuzzySearch

        let loadedConfig = vault.load()
        self.config = loadedConfig
        self.localDirectory = localFs.defaultDirectory()

        applyAppearance(loadedConfig.appearance)
        updateActiveProfileBadge()
        reloadDiscoveredProfiles()
        hydrateFromLocalCache()
    }

    deinit {
        glacierPollTask?.cancel()
    }

    func startLifecycle() async {
        startGlacierPollingLoop()
        await loadLocalDirectory(localDirectory)
        await loadBuckets()
        await pollTrackedGlacierRestores()
    }

    private func startGlacierPollingLoop() {
        glacierPollTask?.cancel()
        glacierPollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                guard !Task.isCancelled, let self else { break }
                self.refreshIndexAgeDisplay()
                await self.pollTrackedGlacierRestores()
            }
        }
    }

    // MARK: - Appearance & Profiles

    func applyAppearance(_ preference: AppAppearancePreference) {
        switch preference {
        case .system: preferredColorScheme = nil
        case .light: preferredColorScheme = .light
        case .dark: preferredColorScheme = .dark
        }
    }

    func toggleLightDarkTheme(currentScheme: ColorScheme) {
        let next: AppAppearancePreference = (currentScheme == .dark) ? .light : .dark
        config.appearance = next
        applyAppearance(next)
        try? vault.save(config)
    }

    func reloadDiscoveredProfiles() {
        discoveredProfiles = profileDiscovery.discoverProfiles()
        if !discoveredProfiles.isEmpty,
           !discoveredProfiles.contains(where: { $0.name.caseInsensitiveCompare(config.activeProfileName) == .orderedSame }) {
            config.activeProfileName = discoveredProfiles[0].name
            if let region = discoveredProfiles[0].region, !region.isEmpty {
                config.region = region
            }
            updateActiveProfileBadge()
        }
    }

    func switchProfile(_ entry: AwsProfileEntry) async {
        config.authSource = .profile
        config.activeProfileName = entry.name
        if let region = entry.region, !region.isEmpty {
            config.region = region
        }
        try? vault.save(config)
        updateActiveProfileBadge()
        selectedBucket = nil
        hydrateFromLocalCache()
        await loadBuckets()
        await pollTrackedGlacierRestores()
    }

    func testCredentials(_ candidate: AwsProfileConfig) async -> CredentialTestResult {
        isTestingCredentials = true
        credentialStatusText = "Testing AWS credentials..."
        defer { isTestingCredentials = false }

        let result = await s3Service.testCredentials(config: candidate)
        lastCredentialTestSucceeded = result.isSuccess
        if result.isSuccess {
            credentialStatusText = "STS Verified · \(result.arn ?? result.accountId ?? "Connected")"
        } else {
            credentialStatusText = "Connection failed: \(result.errorMessage ?? "Unknown error")"
        }
        return result
    }

    func saveSettings(_ updated: AwsProfileConfig) async {
        let authChanged = updated.authSource != config.authSource
            || updated.activeProfileName != config.activeProfileName
            || updated.region != config.region
            || updated.accessKeyId != config.accessKeyId
            || updated.customServiceUrl != config.customServiceUrl

        config = updated
        applyAppearance(updated.appearance)
        do {
            try vault.save(updated)
        } catch {
            errorBannerMessage = "Failed to save settings: \(error.localizedDescription)"
        }
        updateActiveProfileBadge()

        if authChanged {
            selectedBucket = nil
            hydrateFromLocalCache()
            await loadBuckets()
            await pollTrackedGlacierRestores()
        }
    }

    // MARK: - Local Mac Filesystem

    func loadLocalDirectory(_ path: String) async {
        let expanded = (path as NSString).standardizingPath
        guard FileManager.default.fileExists(atPath: expanded) else { return }

        localDirectory = expanded
        localBreadcrumbs = localFs.breadcrumbs(for: expanded)
        let items = await localFs.listDirectory(at: expanded)
        localFiles = items
        selectedLocalFileId = nil
        let totalBytes = items.filter { !$0.isDirectory }.reduce(Int64(0)) { $0 + $1.sizeBytes }
        localSummary = "\(items.count) items · \(FormattingHelpers.formatBytes(totalBytes))"
    }

    func navigateLocalUp() async {
        if let parent = localFs.parentDirectory(of: localDirectory) {
            await loadLocalDirectory(parent)
        }
    }

    // MARK: - S3 Browsing

    func loadBuckets() async {
        isBusy = true
        errorBannerMessage = nil
        statusMessage = "Loading S3 buckets..."
        defer {
            isBusy = false
            statusMessage = ""
        }

        do {
            let fetched = try await s3Service.listBuckets(config: config)
            buckets = fetched
            saveLocalCache()

            if let first = fetched.first {
                let target = selectedBucket.flatMap { current in
                    fetched.first(where: { $0.name == current.name })
                } ?? first
                await selectBucket(target, prefix: "")
            } else {
                selectedBucket = nil
                s3Objects = []
                s3Breadcrumbs = []
                s3Summary = "No buckets found"
                bucketRegionLabel = config.region
                bucketObjectsLabel = "0 objects"
            }
        } catch {
            errorBannerMessage = "Unable to connect to AWS S3: \(SentryScrubber.scrub(error.localizedDescription)) Open Settings (⌘,) to choose an AWS CLI profile or enter IAM keys."
            s3Summary = buckets.isEmpty ? "Not connected" : "Offline (showing cached buckets)"
        }
    }

    func selectBucket(_ bucket: S3BucketItem, prefix: String = "") async {
        selectedBucket = bucket
        currentPrefix = prefix
        bucketRegionLabel = bucket.region
        activeSection = .browser
        await refreshCurrentBucket()
    }

    func refreshCurrentBucket() async {
        guard let bucket = selectedBucket else { return }
        isBusy = true
        errorBannerMessage = nil
        statusMessage = "Listing s3://\(bucket.name)/\(currentPrefix)..."
        defer {
            isBusy = false
            statusMessage = ""
        }

        do {
            let objects = try await s3Service.listObjects(
                config: config,
                bucketName: bucket.name,
                prefix: currentPrefix,
                bucketRegion: bucket.region
            )
            s3Objects = objects
            selectedS3ObjectId = nil

            var fileCount = 0
            var totalBytes: Int64 = 0
            var restoresChanged = false

            for obj in objects where !obj.isPrefix {
                fileCount += 1
                totalBytes += obj.sizeBytes
                if obj.storageClass.requiresRestore &&
                    (obj.restoreInfo.state == .restoring || obj.restoreInfo.state == .ready) {
                    trackDiscoveredRestore(obj)
                    restoresChanged = true
                } else if obj.storageClass.requiresRestore && obj.restoreInfo.state == .frozen {
                    syncIndexedObjectRestore(bucketName: obj.bucketName, key: obj.key, restoreInfo: obj.restoreInfo)
                }
            }

            if restoresChanged {
                saveLocalCache()
            }

            rebuildS3Breadcrumbs()
            s3Summary = "\(fileCount) objects · \(FormattingHelpers.formatBytes(totalBytes))"
            bucketObjectsLabel = "\(fileCount) · \(FormattingHelpers.formatBytes(totalBytes))"
            refreshGlacierInfoBanner()
        } catch {
            errorBannerMessage = "Failed to list s3://\(bucket.name)/\(currentPrefix): \(SentryScrubber.scrub(error.localizedDescription))"
        }
    }

    func navigateS3Up() async {
        guard let bucket = selectedBucket, !currentPrefix.isEmpty else { return }
        let trimmed = currentPrefix.hasSuffix("/") ? String(currentPrefix.dropLast()) : currentPrefix
        let parentPrefix: String
        if let lastSlash = trimmed.lastIndex(of: "/") {
            parentPrefix = String(trimmed[...lastSlash])
        } else {
            parentPrefix = ""
        }
        await selectBucket(bucket, prefix: parentPrefix)
    }

    // MARK: - Uploads & Downloads

    func startUpload(localFile: LocalFileItem) {
        guard !localFile.isDirectory, let bucket = selectedBucket else { return }

        let key = currentPrefix.isEmpty
            ? localFile.name
            : "\(currentPrefix.trimmingCharacters(in: CharacterSet(charactersIn: "/")))/\(localFile.name)"

        let partSizeMb: Int? = localFile.sizeBytes >= 16 * 1024 * 1024
            ? (localFile.sizeBytes >= 2 * 1024 * 1024 * 1024 ? 64 : max(5, config.multipartPartSizeMb))
            : nil

        let job = TransferJob(
            direction: .upload,
            fileName: localFile.name,
            localPath: localFile.fullPath,
            bucketName: bucket.name,
            objectKey: key,
            totalBytes: localFile.sizeBytes,
            multipartPartSizeMb: partSizeMb
        )

        transfers.insert(job, at: 0)
        let capturedConfig = config
        let capturedRegion = bucket.region

        let task = Task { [weak self] in
            guard let self else { return }
            await self.s3Service.uploadFile(
                config: capturedConfig,
                job: job,
                bucketRegion: capturedRegion
            ) { [weak self] updated in
                Task { @MainActor in
                    self?.upsertTransfer(updated)
                }
            }
            self.activeTransferTasks.removeValue(forKey: job.id)
            if self.transfers.first(where: { $0.id == job.id })?.state == .completed {
                await self.refreshCurrentBucket()
            }
        }
        activeTransferTasks[job.id] = task
    }

    func startDownload(remoteObject: S3ObjectItem) {
        if remoteObject.isPrefix {
            showNotice("Select a file object rather than a folder prefix to download.")
            return
        }

        if !remoteObject.canDownloadDirectly {
            if remoteObject.restoreInfo.state == .restoring {
                showNotice("\(remoteObject.displayName) is currently restoring from \(remoteObject.storageClass.awsCode). Wait until status is Ready.")
            } else {
                // Open the Glacier Restore configuration sheet directly for frozen objects!
                restoreTargetObject = remoteObject
            }
            return
        }

        let destPath = (localDirectory as NSString).appendingPathComponent(remoteObject.displayName)
        let bucketRegion = buckets.first(where: { $0.name == remoteObject.bucketName })?.region ?? config.region
        let job = TransferJob(
            direction: .download,
            fileName: remoteObject.displayName,
            localPath: destPath,
            bucketName: remoteObject.bucketName,
            objectKey: remoteObject.key,
            totalBytes: remoteObject.sizeBytes
        )

        transfers.insert(job, at: 0)
        let capturedConfig = config

        let task = Task { [weak self] in
            guard let self else { return }
            await self.s3Service.downloadFile(
                config: capturedConfig,
                job: job,
                bucketRegion: bucketRegion
            ) { [weak self] updated in
                Task { @MainActor in
                    self?.upsertTransfer(updated)
                }
            }
            self.activeTransferTasks.removeValue(forKey: job.id)
            if self.transfers.first(where: { $0.id == job.id })?.state == .completed {
                await self.loadLocalDirectory(self.localDirectory)
            }
        }
        activeTransferTasks[job.id] = task
    }

    func cancelTransfer(id: UUID) {
        activeTransferTasks[id]?.cancel()
        activeTransferTasks.removeValue(forKey: id)
        if let idx = transfers.firstIndex(where: { $0.id == id }), transfers[idx].isActive {
            transfers[idx].state = .cancelled
        }
    }

    func cancelAllTransfers() {
        for (id, task) in activeTransferTasks {
            task.cancel()
            if let idx = transfers.firstIndex(where: { $0.id == id }), transfers[idx].isActive {
                transfers[idx].state = .cancelled
            }
        }
        activeTransferTasks.removeAll()
    }

    func clearCompletedTransfers() {
        transfers.removeAll { !$0.isActive }
    }

    // MARK: - Glacier Restore

    func startGlacierRestore(object: S3ObjectItem, tier: GlacierRestoreTier, retentionDays: Int) async throws {
        let bucketRegion = buckets.first(where: { $0.name == object.bucketName })?.region ?? config.region
        try await s3Service.startRestore(
            config: config,
            bucketName: object.bucketName,
            objectKey: object.key,
            bucketRegion: bucketRegion,
            storageClass: object.storageClass,
            tier: tier,
            retentionDays: retentionDays
        )

        let now = Date()
        let expectedReady = now.addingTimeInterval(
            RestoreTierPolicy.estimateRestoreDuration(storageClass: object.storageClass, tier: tier)
        )
        let restoreInfo = RestoreInfo(state: .restoring, expiryDateUtc: nil, rawHeader: #"ongoing-request="true""#)

        glacierRestores.removeAll { $0.bucketName == object.bucketName && $0.objectKey == object.key }
        let job = GlacierRestoreJob(
            bucketName: object.bucketName,
            objectKey: object.key,
            fileName: object.displayName,
            sizeBytes: object.sizeBytes,
            storageClass: object.storageClass,
            tier: tier,
            retentionDays: retentionDays,
            restoreInfo: restoreInfo,
            requestedAtUtc: now,
            expectedReadyAtUtc: expectedReady,
            lastPolledAtUtc: now,
            isTierEstimated: false
        )
        glacierRestores.insert(job, at: 0)
        syncIndexedObjectRestore(bucketName: object.bucketName, key: object.key, restoreInfo: restoreInfo)
        saveLocalCache()
        refreshGlacierInfoBanner()
        runFuzzySearch()
        await refreshCurrentBucket()
    }

    func pollTrackedGlacierRestores() async {
        guard !glacierRestores.isEmpty else { return }
        var polledAny = false
        let snapshot = glacierRestores

        for job in snapshot {
            let region = buckets.first(where: { $0.name == job.bucketName })?.region ?? config.region
            do {
                let updated = try await s3Service.getRestoreStatus(
                    config: config,
                    bucketName: job.bucketName,
                    objectKey: job.objectKey,
                    bucketRegion: region,
                    storageClass: job.storageClass
                )
                if let idx = glacierRestores.firstIndex(where: { $0.id == job.id }) {
                    glacierRestores[idx].restoreInfo = updated
                    glacierRestores[idx].lastPolledAtUtc = Date()
                }
                syncIndexedObjectRestore(bucketName: job.bucketName, key: job.objectKey, restoreInfo: updated)
                polledAny = true
            } catch {
                // Keep cached state on transient failure
            }
        }

        if polledAny {
            lastRestorePollUtc = Date()
            saveLocalCache()
            runFuzzySearch()
        }
        refreshIndexAgeDisplay()
    }

    func pollSingleGlacierRestore(_ job: GlacierRestoreJob) async {
        let region = buckets.first(where: { $0.name == job.bucketName })?.region ?? config.region
        do {
            let updated = try await s3Service.getRestoreStatus(
                config: config,
                bucketName: job.bucketName,
                objectKey: job.objectKey,
                bucketRegion: region,
                storageClass: job.storageClass
            )
            if let idx = glacierRestores.firstIndex(where: { $0.id == job.id }) {
                glacierRestores[idx].restoreInfo = updated
                glacierRestores[idx].lastPolledAtUtc = Date()
            }
            syncIndexedObjectRestore(bucketName: job.bucketName, key: job.objectKey, restoreInfo: updated)
            lastRestorePollUtc = Date()
            saveLocalCache()
            refreshIndexAgeDisplay()
            runFuzzySearch()
        } catch {
            showNotice("Unable to refresh restore status: \(error.localizedDescription)")
        }
    }

    func removeGlacierRestore(_ job: GlacierRestoreJob) {
        glacierRestores.removeAll { $0.id == job.id }
        saveLocalCache()
        refreshGlacierInfoBanner()
    }

    // MARK: - Search & Local Index Cache

    func indexAllBuckets() async {
        if buckets.isEmpty {
            await loadBuckets()
        }

        isIndexing = true
        searchMatchSummary = "Reindexing objects across all S3 buckets..."
        defer { isIndexing = false }

        var allObjects: [S3ObjectItem] = []
        var bucketsIndexed = 0

        for bucket in buckets {
            do {
                let items = try await s3Service.listAllObjectsInBucket(
                    config: config,
                    bucketName: bucket.name,
                    bucketRegion: bucket.region,
                    maxObjects: 2000
                )
                allObjects.append(contentsOf: items)
                bucketsIndexed += 1

                for obj in items where obj.storageClass.requiresRestore {
                    if obj.restoreInfo.state == .restoring || obj.restoreInfo.state == .ready {
                        trackDiscoveredRestore(obj)
                    }
                }
            } catch {
                // Skip buckets where IAM denies ListBucket
            }
        }

        indexedObjects = allObjects
        indexedBucketCount = bucketsIndexed
        indexedObjectCount = allObjects.count
        lastIndexedAtUtc = Date()

        saveLocalCache()
        refreshIndexAgeDisplay()
        runFuzzySearch()
    }

    func runFuzzySearch() {
        let corpus: [S3ObjectItem] = !indexedObjects.isEmpty
            ? indexedObjects
            : s3Objects.filter { !$0.isPrefix }

        let allMatches = fuzzySearch.search(
            candidates: corpus,
            query: searchQuery,
            filter: .all,
            bucketScope: searchBucketScope
        )
        allMatchesCount = allMatches.count
        deepArchiveMatchesCount = allMatches.filter { FuzzySearchEngine.matchesFilter($0.item, filter: .deepArchive) }.count
        restoredReadyMatchesCount = allMatches.filter { FuzzySearchEngine.matchesFilter($0.item, filter: .restoredReady) }.count
        standardMatchesCount = allMatches.filter { FuzzySearchEngine.matchesFilter($0.item, filter: .standard) }.count

        let visible: [FuzzySearchMatch] = activeSearchFilter == .all
            ? allMatches
            : allMatches.filter { FuzzySearchEngine.matchesFilter($0.item, filter: activeSearchFilter) }

        searchResults = Array(visible.prefix(250))

        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if indexedObjects.isEmpty && lastIndexedAtUtc == nil {
            searchMatchSummary = visible.isEmpty
                ? "No local index yet — click Reindex All Buckets to index your buckets."
                : "\(visible.count) objects in current bucket (click Reindex All Buckets to index all buckets)"
        } else if trimmed.isEmpty {
            searchMatchSummary = "\(visible.count) objects indexed across \(max(1, indexedBucketCount)) bucket(s)"
        } else {
            searchMatchSummary = "\(visible.count) matches for \"\(trimmed)\""
        }
    }

    func hydrateFromLocalCache() {
        let key = indexStore.profileKey(for: config)
        let state = indexStore.load(profileKey: key)

        buckets = state.buckets
        indexedObjects = state.indexedObjects
        indexedObjectCount = indexedObjects.count
        let uniqueBuckets = Set(indexedObjects.map { $0.bucketName.lowercased() })
        indexedBucketCount = uniqueBuckets.isEmpty && state.lastIndexedAtUtc != nil ? buckets.count : uniqueBuckets.count
        lastIndexedAtUtc = state.lastIndexedAtUtc
        glacierRestores = state.glacierRestores.sorted { $0.requestedAtUtc > $1.requestedAtUtc }

        refreshIndexAgeDisplay()
        runFuzzySearch()
    }

    func saveLocalCache() {
        let state = LocalProfileCacheState(
            profileKey: indexStore.profileKey(for: config),
            lastIndexedAtUtc: lastIndexedAtUtc,
            buckets: buckets,
            indexedObjects: indexedObjects,
            glacierRestores: glacierRestores
        )
        try? indexStore.save(state)
    }

    func refreshIndexAgeDisplay() {
        if let ts = lastIndexedAtUtc {
            let age = FormattingHelpers.formatAge(ts)
            indexAgeLabel = "Indexed \(age) · \(indexedBucketCount) bucket(s) · \(indexedObjectCount) objects"
            indexSidebarAgeText = age
        } else {
            indexAgeLabel = "Not indexed yet"
            indexSidebarAgeText = "Not indexed"
        }

        if let polled = lastRestorePollUtc {
            lastRestorePollLabel = "Auto-polling every 60s · Last checked \(FormattingHelpers.formatAge(polled))"
        } else {
            lastRestorePollLabel = "Auto-polling S3 RestoreObject status every 60s"
        }

        refreshGlacierInfoBanner()
    }

    // MARK: - Private Helpers

    private func upsertTransfer(_ updated: TransferJob) {
        if let idx = transfers.firstIndex(where: { $0.id == updated.id }) {
            transfers[idx] = updated
        } else {
            transfers.insert(updated, at: 0)
        }
    }

    private func trackDiscoveredRestore(_ obj: S3ObjectItem) {
        if let idx = glacierRestores.firstIndex(where: { $0.bucketName == obj.bucketName && $0.objectKey == obj.key }) {
            glacierRestores[idx].restoreInfo = obj.restoreInfo
            glacierRestores[idx].lastPolledAtUtc = Date()
            syncIndexedObjectRestore(bucketName: obj.bucketName, key: obj.key, restoreInfo: obj.restoreInfo)
            return
        }

        let now = Date()
        let defaultTier: GlacierRestoreTier = .standard
        let job = GlacierRestoreJob(
            bucketName: obj.bucketName,
            objectKey: obj.key,
            fileName: obj.displayName,
            sizeBytes: obj.sizeBytes,
            storageClass: obj.storageClass,
            tier: defaultTier,
            retentionDays: config.defaultRetentionDays,
            restoreInfo: obj.restoreInfo,
            requestedAtUtc: now,
            expectedReadyAtUtc: obj.restoreInfo.state == .restoring
                ? now.addingTimeInterval(RestoreTierPolicy.estimateRestoreDuration(storageClass: obj.storageClass, tier: defaultTier))
                : nil,
            lastPolledAtUtc: now,
            isTierEstimated: true
        )
        glacierRestores.insert(job, at: 0)
        syncIndexedObjectRestore(bucketName: obj.bucketName, key: obj.key, restoreInfo: obj.restoreInfo)
    }

    private func syncIndexedObjectRestore(bucketName: String, key: String, restoreInfo: RestoreInfo) {
        if let idx = indexedObjects.firstIndex(where: {
            $0.bucketName.caseInsensitiveCompare(bucketName) == .orderedSame && $0.key == key
        }) {
            indexedObjects[idx] = indexedObjects[idx].withRestoreInfo(restoreInfo)
        }
    }

    private func rebuildS3Breadcrumbs() {
        guard let bucket = selectedBucket else {
            s3Breadcrumbs = []
            return
        }
        var crumbs = [BreadcrumbSegment(label: "s3://\(bucket.name)", targetPath: "")]
        var running = ""
        for seg in currentPrefix.split(separator: "/") {
            running = running.isEmpty ? "\(seg)/" : "\(running)\(seg)/"
            crumbs.append(BreadcrumbSegment(label: String(seg), targetPath: running))
        }
        s3Breadcrumbs = crumbs
    }

    private func refreshGlacierInfoBanner() {
        let restoring = glacierRestores.filter(\.isRestoring)
        let ready = glacierRestores.filter(\.isReady)

        if let first = restoring.first {
            let eta = FormattingHelpers.formatCountdown(targetUtc: first.effectiveExpectedReadyUtc)
            let readySuffix = ready.isEmpty ? "" : " · \(ready.count) ready to download"
            if restoring.count == 1 {
                glacierInfoBannerMessage = "Glacier restore in progress for \(first.fileName) (Est. ready in \(eta))\(readySuffix)"
            } else {
                glacierInfoBannerMessage = "\(restoring.count) Glacier restores in progress — next: \(first.fileName) (\(eta))\(readySuffix)"
            }
        } else if let first = ready.first {
            let rem = first.restoreInfo.formatRemainingWindow()
            if ready.count == 1 {
                glacierInfoBannerMessage = "Restored file ready to download: \(first.fileName)\(rem.isEmpty ? "" : " · \(rem) left")"
            } else {
                glacierInfoBannerMessage = "\(ready.count) restored Glacier files ready to download — \(first.fileName)"
            }
        } else {
            glacierInfoBannerMessage = nil
        }
    }

    private func updateActiveProfileBadge() {
        activeProfileBadge = config.authSource == .explicitKeys
            ? "IAM · \(config.region)"
            : config.activeProfileName
    }

    func showNotice(_ message: String) {
        transientNotice = message
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            if self?.transientNotice == message {
                self?.transientNotice = nil
            }
        }
    }
}
