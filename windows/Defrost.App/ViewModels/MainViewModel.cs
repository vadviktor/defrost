using System.Collections.ObjectModel;
using CommunityToolkit.Mvvm.ComponentModel;
using Defrost.App.Services;
using Defrost.Core.Models;
using Defrost.Core.Services;
using Microsoft.UI.Dispatching;

namespace Defrost.App.ViewModels;

public sealed partial class MainViewModel : ObservableObject
{
    private readonly IAwsProfileDiscoveryService _profileDiscovery;
    private readonly ICredentialVaultService _vault;
    private readonly ILocalIndexStoreService _indexStore;
    private readonly IS3ClientService _s3Service;
    private readonly LocalFileSystemService _localFs;
    private readonly FuzzySearchEngine _fuzzySearch;
    private readonly AppUpdateService _updateService;
    private readonly List<S3ObjectItem> _indexedObjects = [];
    private AppUpdateCheckResult? _pendingUpdateResult;
    private DispatcherQueue? _dispatcherQueue;
    private DispatcherQueueTimer? _glacierPollTimer;

    public ObservableCollection<AwsProfileEntry> DiscoveredProfiles { get; } = [];
    public ObservableCollection<S3BucketItem> Buckets { get; } = [];
    public ObservableCollection<LocalFileRowVm> LocalFiles { get; } = [];
    public ObservableCollection<S3ObjectRowVm> S3Objects { get; } = [];
    public ObservableCollection<BreadcrumbSegment> LocalBreadcrumbs { get; } = [];
    public ObservableCollection<BreadcrumbSegment> S3Breadcrumbs { get; } = [];
    public ObservableCollection<TransferJobRowVm> Transfers { get; } = [];
    public ObservableCollection<GlacierRestoreRowVm> GlacierRestores { get; } = [];
    public ObservableCollection<SearchResultRowVm> SearchResults { get; } = [];

    public string[] CommonAwsRegions { get; } =
    [
        "us-west-2",
        "us-east-1",
        "us-east-2",
        "us-west-1",
        "eu-central-1",
        "eu-west-1",
        "eu-west-2",
        "ap-southeast-1",
        "ap-northeast-1"
    ];

    public string CredentialsFilePath => _profileDiscovery.CredentialsFilePath;

    [ObservableProperty]
    public partial AwsProfileConfig Config { get; set; } = new();

    [ObservableProperty]
    public partial string ActiveProfileBadge { get; set; } = "default";

    [ObservableProperty]
    public partial bool IsDarkTheme { get; set; }

    [ObservableProperty]
    public partial string LocalDirectory { get; set; } = string.Empty;

    [ObservableProperty]
    public partial string LocalSummary { get; set; } = "0 items";

    [ObservableProperty]
    public partial S3BucketItem? SelectedBucket { get; set; }

    [ObservableProperty]
    public partial string CurrentPrefix { get; set; } = string.Empty;

    [ObservableProperty]
    public partial string S3Summary { get; set; } = "No bucket selected";

    [ObservableProperty]
    public partial string BucketRegionLabel { get; set; } = "—";

    [ObservableProperty]
    public partial string BucketObjectsLabel { get; set; } = "—";

    [ObservableProperty]
    public partial bool IsBusy { get; set; }

    [ObservableProperty]
    public partial string StatusMessage { get; set; } = string.Empty;

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasErrorBanner))]
    public partial string? ErrorBannerMessage { get; set; }

    public bool HasErrorBanner => !string.IsNullOrWhiteSpace(ErrorBannerMessage);

    [ObservableProperty]
    public partial string? GlacierInfoBannerMessage { get; set; }

    [ObservableProperty]
    public partial int ActiveTransferCount { get; set; }

    [ObservableProperty]
    public partial int ActiveGlacierRestoreCount { get; set; }

    [ObservableProperty]
    public partial int ReadyGlacierRestoreCount { get; set; }

    [ObservableProperty]
    public partial int TrackedGlacierCount { get; set; }

    [ObservableProperty]
    public partial int TotalActivityBadgeCount { get; set; }

    [ObservableProperty]
    public partial string AggregateSpeedText { get; set; } = "0 MB/s";

    [ObservableProperty]
    public partial string FooterTransferSummary { get; set; } = "Idle · No active transfers";

    [ObservableProperty]
    public partial DateTimeOffset? LastIndexedAtUtc { get; set; }

    [ObservableProperty]
    public partial string IndexAgeLabel { get; set; } = "Not indexed yet";

    [ObservableProperty]
    public partial string IndexSidebarAgeText { get; set; } = "Not indexed";

    [ObservableProperty]
    public partial DateTimeOffset? LastRestorePollUtc { get; set; }

    [ObservableProperty]
    public partial string LastRestorePollLabel { get; set; } = "Auto-polling S3 RestoreObject status every 60s";

    // Search state
    [ObservableProperty]
    public partial string SearchQuery { get; set; } = string.Empty;

    [ObservableProperty]
    public partial SearchStorageFilter ActiveSearchFilter { get; set; } = SearchStorageFilter.All;

    [ObservableProperty]
    public partial int IndexedBucketCount { get; set; }

    [ObservableProperty]
    public partial int IndexedObjectCount { get; set; }

    [ObservableProperty]
    public partial int AllMatchesCount { get; set; }

    [ObservableProperty]
    public partial int DeepArchiveMatchesCount { get; set; }

    [ObservableProperty]
    public partial int RestoredReadyMatchesCount { get; set; }

    [ObservableProperty]
    public partial int StandardMatchesCount { get; set; }

    [ObservableProperty]
    public partial string SearchMatchSummary { get; set; } = "Click Reindex All Buckets to build your local search index.";

    [ObservableProperty]
    public partial bool IsIndexing { get; set; }

    // Settings test state
    [ObservableProperty]
    public partial bool IsTestingCredentials { get; set; }

    [ObservableProperty]
    public partial bool LastCredentialTestSucceeded { get; set; }

    [ObservableProperty]
    public partial string CredentialStatusText { get; set; } = "Not tested yet";

    // Velopack update state
    [ObservableProperty]
    public partial string CurrentAppVersion { get; set; } = "0.1.0";

    [ObservableProperty]
    public partial string InstallModeLabel { get; set; } = "Local Dev";

    [ObservableProperty]
    public partial bool IsUpdateAvailable { get; set; }

    [ObservableProperty]
    public partial string UpdateBannerMessage { get; set; } = string.Empty;

    [ObservableProperty]
    public partial string UpdateStatusText { get; set; } = "Updates are fetched from GitHub Releases (vadviktor/defrost).";

    [ObservableProperty]
    public partial bool IsCheckingForUpdates { get; set; }

    [ObservableProperty]
    public partial bool IsDownloadingUpdate { get; set; }

    [ObservableProperty]
    public partial int UpdateDownloadProgress { get; set; }

    public event EventHandler<bool>? ThemeChanged;

    public MainViewModel(
        IAwsProfileDiscoveryService profileDiscovery,
        ICredentialVaultService vault,
        ILocalIndexStoreService indexStore,
        IS3ClientService s3Service,
        LocalFileSystemService localFs,
        FuzzySearchEngine fuzzySearch,
        AppUpdateService updateService)
    {
        _profileDiscovery = profileDiscovery;
        _vault = vault;
        _indexStore = indexStore;
        _s3Service = s3Service;
        _localFs = localFs;
        _fuzzySearch = fuzzySearch;
        _updateService = updateService;

        Config = _vault.Load();
        IsDarkTheme = Config.PreferDarkTheme;
        CurrentAppVersion = $"v{_updateService.GetCurrentVersion(Config)}";
        InstallModeLabel = _updateService.IsInstalledViaVelopack(Config) ? "Velopack" : "Local Dev";
        UpdateActiveProfileBadge();
        ReloadDiscoveredProfiles();
        LocalDirectory = _localFs.GetDefaultDirectory();

        // Immediately hydrate persisted index and Glacier restore state before any network call
        HydrateFromLocalCache();
    }

    public void AttachDispatcher(DispatcherQueue dispatcherQueue)
    {
        _dispatcherQueue = dispatcherQueue;
        if (_glacierPollTimer is null)
        {
            _glacierPollTimer = dispatcherQueue.CreateTimer();
            _glacierPollTimer.Interval = TimeSpan.FromSeconds(60);
            _glacierPollTimer.Tick += async (_, _) =>
            {
                RefreshIndexAgeDisplay();
                await PollTrackedGlacierRestoresAsync();
            };
            _glacierPollTimer.Start();
        }
    }

    /// <summary>
    /// Startup routine: uses the locally persisted index without reindexing all buckets,
    /// refreshes local files and active bucket view, and immediately polls S3 HeadObject
    /// for all tracked Glacier restorations so statuses are up-to-date right after launch.
    /// </summary>
    public async Task InitializeAsync()
    {
        await LoadLocalDirectoryAsync(LocalDirectory);
        await LoadBucketsAsync();
        await PollTrackedGlacierRestoresAsync();

        if (Config.AutoCheckUpdates && _updateService.IsInstalledViaVelopack(Config))
        {
            _ = CheckForUpdatesAsync(silent: true);
        }
    }

    public async Task CheckForUpdatesAsync(bool silent = false, AwsProfileConfig? overrideConfig = null)
    {
        if (IsCheckingForUpdates || IsDownloadingUpdate)
        {
            return;
        }

        IsCheckingForUpdates = true;
        if (!silent)
        {
            UpdateStatusText = "Checking GitHub Releases for updates...";
        }

        try
        {
            var result = await _updateService.CheckForUpdatesAsync(overrideConfig ?? Config);
            CurrentAppVersion = $"v{result.CurrentVersion}";
            InstallModeLabel = result.IsInstalled ? "Velopack" : "Local Dev";
            UpdateStatusText = result.StatusMessage;

            if (result.IsUpdateAvailable)
            {
                _pendingUpdateResult = result;
                IsUpdateAvailable = true;
                UpdateBannerMessage = $"Defrost v{result.TargetVersion} is available (currently on v{result.CurrentVersion}).";
            }
            else if (!silent)
            {
                _pendingUpdateResult = null;
                IsUpdateAvailable = false;
                UpdateBannerMessage = string.Empty;
            }
        }
        finally
        {
            IsCheckingForUpdates = false;
        }
    }

    public async Task DownloadAndInstallUpdateAsync()
    {
        if (_pendingUpdateResult is null || IsDownloadingUpdate)
        {
            return;
        }

        IsDownloadingUpdate = true;
        UpdateDownloadProgress = 0;
        UpdateStatusText = $"Downloading Defrost v{_pendingUpdateResult.TargetVersion}...";
        UpdateBannerMessage = $"Downloading Defrost v{_pendingUpdateResult.TargetVersion} (0%)...";

        try
        {
            await _updateService.DownloadAndRestartAsync(_pendingUpdateResult, pct =>
            {
                EnqueueUi(() =>
                {
                    UpdateDownloadProgress = pct;
                    UpdateStatusText = $"Downloading Defrost v{_pendingUpdateResult.TargetVersion} ({pct}%)...";
                    UpdateBannerMessage = $"Downloading Defrost v{_pendingUpdateResult.TargetVersion} ({pct}%)...";
                });
            });
        }
        catch (Exception ex)
        {
            UpdateStatusText = $"Failed to download or apply update: {ex.Message}";
            UpdateBannerMessage = $"Update failed: {ex.Message}";
            IsDownloadingUpdate = false;
        }
    }

    public void HydrateFromLocalCache()
    {
        var profileKey = _indexStore.GetProfileKey(Config);
        var state = _indexStore.Load(profileKey);

        Buckets.Clear();
        foreach (var bucket in state.Buckets)
        {
            Buckets.Add(bucket);
        }

        _indexedObjects.Clear();
        _indexedObjects.AddRange(state.IndexedObjects);
        IndexedObjectCount = _indexedObjects.Count;
        IndexedBucketCount = _indexedObjects
            .Select(o => o.BucketName)
            .Distinct(StringComparer.OrdinalIgnoreCase)
            .Count();

        if (IndexedBucketCount == 0 && state.LastIndexedAtUtc is not null)
        {
            IndexedBucketCount = Buckets.Count;
        }

        LastIndexedAtUtc = state.LastIndexedAtUtc;

        GlacierRestores.Clear();
        foreach (var job in state.GlacierRestores.OrderByDescending(j => j.RequestedAtUtc))
        {
            GlacierRestores.Add(new GlacierRestoreRowVm(job));
        }

        RefreshIndexAgeDisplay();
        RefreshActivityCounters();
        RefreshGlacierInfoBanner();
        RunFuzzySearch();
    }

    public void SaveLocalCache()
    {
        var state = new LocalProfileCacheState
        {
            ProfileKey = _indexStore.GetProfileKey(Config),
            LastIndexedAtUtc = LastIndexedAtUtc,
            Buckets = Buckets.ToList(),
            IndexedObjects = _indexedObjects.ToList(),
            GlacierRestores = GlacierRestores.Select(r => r.Model).ToList()
        };

        try
        {
            _indexStore.Save(state);
        }
        catch
        {
            // Avoid interrupting UI workflows if disk cache write fails
        }
    }

    public void RefreshIndexAgeDisplay()
    {
        if (LastIndexedAtUtc is null)
        {
            IndexAgeLabel = "Not indexed yet";
            IndexSidebarAgeText = "Not indexed";
        }
        else
        {
            var age = FormattingHelpers.FormatAge(LastIndexedAtUtc);
            IndexAgeLabel = $"Indexed {age} · {IndexedBucketCount} bucket(s) · {IndexedObjectCount:N0} objects";
            IndexSidebarAgeText = age;
        }

        foreach (var row in GlacierRestores)
        {
            row.SyncFromModel();
        }

        if (LastRestorePollUtc is DateTimeOffset polled)
        {
            LastRestorePollLabel = $"Auto-polling every 60s · Last checked {FormattingHelpers.FormatAge(polled)}";
        }
        else
        {
            LastRestorePollLabel = "Auto-polling S3 RestoreObject status every 60s";
        }

        RefreshGlacierInfoBanner();
    }

    public void ToggleTheme()
    {
        IsDarkTheme = !IsDarkTheme;
        Config.PreferDarkTheme = IsDarkTheme;
        _vault.Save(Config);
        ThemeChanged?.Invoke(this, IsDarkTheme);
    }

    public void ReloadDiscoveredProfiles()
    {
        DiscoveredProfiles.Clear();
        foreach (var profile in _profileDiscovery.DiscoverProfiles())
        {
            DiscoveredProfiles.Add(profile);
        }

        if (DiscoveredProfiles.Count > 0 &&
            !DiscoveredProfiles.Any(p => string.Equals(p.Name, Config.ActiveProfileName, StringComparison.OrdinalIgnoreCase)))
        {
            Config.ActiveProfileName = DiscoveredProfiles[0].Name;
            if (!string.IsNullOrWhiteSpace(DiscoveredProfiles[0].Region))
            {
                Config.Region = DiscoveredProfiles[0].Region!;
            }
            UpdateActiveProfileBadge();
        }
    }

    public async Task SwitchProfileAsync(AwsProfileEntry profile)
    {
        Config.AuthSource = AwsAuthSource.Profile;
        Config.ActiveProfileName = profile.Name;
        if (!string.IsNullOrWhiteSpace(profile.Region))
        {
            Config.Region = profile.Region;
        }

        _vault.Save(Config);
        UpdateActiveProfileBadge();
        SelectedBucket = null;
        HydrateFromLocalCache();
        await LoadBucketsAsync();
        await PollTrackedGlacierRestoresAsync();
    }

    public async Task<CredentialTestResult> TestCredentialsAsync(AwsProfileConfig candidate)
    {
        IsTestingCredentials = true;
        CredentialStatusText = "Testing AWS credentials...";
        try
        {
            var result = await _s3Service.TestCredentialsAsync(candidate);
            LastCredentialTestSucceeded = result.IsSuccess;
            CredentialStatusText = result.IsSuccess
                ? $"Connected · {result.Arn}"
                : $"Connection failed: {result.ErrorMessage}";
            return result;
        }
        finally
        {
            IsTestingCredentials = false;
        }
    }

    public async Task SaveSettingsAsync(AwsProfileConfig updated)
    {
        Config = updated;
        Config.PreferDarkTheme = IsDarkTheme;
        _vault.Save(Config);
        UpdateActiveProfileBadge();
        SelectedBucket = null;
        HydrateFromLocalCache();
        await LoadBucketsAsync();
        await PollTrackedGlacierRestoresAsync();
    }

    public async Task LoadLocalDirectoryAsync(string path)
    {
        if (string.IsNullOrWhiteSpace(path) || !Directory.Exists(path))
        {
            return;
        }

        LocalDirectory = Path.GetFullPath(path);
        LocalBreadcrumbs.Clear();
        foreach (var (label, fullPath) in _localFs.GetBreadcrumbs(LocalDirectory))
        {
            LocalBreadcrumbs.Add(new BreadcrumbSegment(label, fullPath));
        }

        var items = await _localFs.ListDirectoryAsync(LocalDirectory);
        LocalFiles.Clear();
        long totalBytes = 0;
        foreach (var item in items)
        {
            LocalFiles.Add(new LocalFileRowVm(item));
            if (!item.IsDirectory)
            {
                totalBytes += item.SizeBytes;
            }
        }

        LocalSummary = $"{items.Count} items · {FormattingHelpers.FormatBytes(totalBytes)}";
    }

    public async Task NavigateLocalUpAsync()
    {
        var parent = _localFs.GetParentDirectory(LocalDirectory);
        if (!string.IsNullOrEmpty(parent))
        {
            await LoadLocalDirectoryAsync(parent);
        }
    }

    public async Task LoadBucketsAsync()
    {
        IsBusy = true;
        ErrorBannerMessage = null;
        StatusMessage = "Loading S3 buckets...";
        try
        {
            var buckets = await _s3Service.ListBucketsAsync(Config);
            Buckets.Clear();
            foreach (var bucket in buckets)
            {
                Buckets.Add(bucket);
            }

            SaveLocalCache();

            if (Buckets.Count > 0)
            {
                var nextBucket = SelectedBucket is not null
                    ? Buckets.FirstOrDefault(b => b.Name == SelectedBucket.Name) ?? Buckets[0]
                    : Buckets[0];
                await SelectBucketAsync(nextBucket, string.Empty);
            }
            else
            {
                SelectedBucket = null;
                S3Objects.Clear();
                S3Breadcrumbs.Clear();
                S3Summary = "No buckets found";
                BucketRegionLabel = Config.Region;
                BucketObjectsLabel = "0 objects";
            }
        }
        catch (Exception ex)
        {
            ErrorBannerMessage = $"Unable to connect to AWS S3: {ex.Message} Open Settings to select an AWS CLI profile or enter credentials.";
            S3Summary = Buckets.Count > 0 ? "Offline (showing cached buckets)" : "Not connected";
        }
        finally
        {
            IsBusy = false;
            StatusMessage = string.Empty;
        }
    }

    public async Task SelectBucketAsync(S3BucketItem bucket, string prefix = "")
    {
        SelectedBucket = bucket;
        CurrentPrefix = prefix;
        BucketRegionLabel = bucket.Region;
        await RefreshCurrentBucketAsync();
    }

    public async Task RefreshCurrentBucketAsync()
    {
        if (SelectedBucket is null)
        {
            return;
        }

        IsBusy = true;
        ErrorBannerMessage = null;
        StatusMessage = $"Listing s3://{SelectedBucket.Name}/{CurrentPrefix}...";
        try
        {
            var objects = await _s3Service.ListObjectsAsync(Config, SelectedBucket.Name, CurrentPrefix);
            S3Objects.Clear();
            long totalBytes = 0;
            var fileCount = 0;
            var restoresChanged = false;

            foreach (var obj in objects)
            {
                S3Objects.Add(new S3ObjectRowVm(obj));
                if (!obj.IsPrefix)
                {
                    fileCount++;
                    totalBytes += obj.SizeBytes;
                    if (obj.StorageClass.RequiresRestore() &&
                        obj.RestoreInfo.State is RestoreState.Restoring or RestoreState.Ready)
                    {
                        TrackDiscoveredRestore(obj);
                        restoresChanged = true;
                    }
                    else if (obj.StorageClass.RequiresRestore() && obj.RestoreInfo.State == RestoreState.Frozen)
                    {
                        // Keep index in sync if a tracked restore expired
                        SyncIndexedObjectRestore(obj.BucketName, obj.Key, obj.RestoreInfo);
                    }
                }
            }

            if (restoresChanged)
            {
                SaveLocalCache();
            }

            RebuildS3Breadcrumbs();
            S3Summary = $"{fileCount} objects · {FormattingHelpers.FormatBytes(totalBytes)}";
            BucketObjectsLabel = $"{fileCount:N0} · {FormattingHelpers.FormatBytes(totalBytes)}";
            RefreshActivityCounters();
            RefreshGlacierInfoBanner();
        }
        catch (Exception ex)
        {
            ErrorBannerMessage = $"Failed to list s3://{SelectedBucket.Name}/{CurrentPrefix}: {ex.Message}";
        }
        finally
        {
            IsBusy = false;
            StatusMessage = string.Empty;
        }
    }

    public async Task NavigateS3UpAsync()
    {
        if (SelectedBucket is null || string.IsNullOrEmpty(CurrentPrefix))
        {
            return;
        }

        var trimmed = CurrentPrefix.TrimEnd('/');
        var lastSlash = trimmed.LastIndexOf('/');
        var parentPrefix = lastSlash >= 0 ? trimmed[..(lastSlash + 1)] : string.Empty;
        await SelectBucketAsync(SelectedBucket, parentPrefix);
    }

    public void StartUpload(LocalFileItem localFile)
    {
        if (localFile.IsDirectory || SelectedBucket is null)
        {
            return;
        }

        var key = string.IsNullOrEmpty(CurrentPrefix)
            ? localFile.Name
            : $"{CurrentPrefix.TrimEnd('/')}/{localFile.Name}";

        var partSizeMb = localFile.SizeBytes >= 16L * 1024 * 1024
            ? (localFile.SizeBytes >= 2L * 1024 * 1024 * 1024 ? 64 : 16)
            : (int?)null;

        var job = new TransferJob
        {
            Direction = TransferDirection.Upload,
            FileName = localFile.Name,
            LocalPath = localFile.FullPath,
            BucketName = SelectedBucket.Name,
            ObjectKey = key,
            TotalBytes = localFile.SizeBytes,
            MultipartPartSizeMb = partSizeMb
        };

        var rowVm = new TransferJobRowVm(job);
        Transfers.Insert(0, rowVm);
        RefreshActivityCounters();

        _ = Task.Run(async () =>
        {
            await _s3Service.UploadFileAsync(Config, job, _ =>
            {
                EnqueueUi(() =>
                {
                    rowVm.SyncFromModel();
                    RefreshActivityCounters();
                });
            });

            if (job.State == TransferState.Completed)
            {
                EnqueueUi(async () => await RefreshCurrentBucketAsync());
            }
        });
    }

    public bool TryStartDownload(S3ObjectItem remoteObject, out string? blockedReason)
    {
        blockedReason = null;
        if (remoteObject.IsPrefix)
        {
            blockedReason = "Select a file object rather than a folder prefix to download.";
            return false;
        }

        if (!remoteObject.CanDownloadDirectly)
        {
            blockedReason = remoteObject.RestoreInfo.State == RestoreState.Restoring
                ? $"{remoteObject.DisplayName} is currently restoring from {remoteObject.StorageClass.ToAwsCode()}. Wait until status is Ready."
                : $"{remoteObject.DisplayName} is archived in {remoteObject.StorageClass.ToAwsCode()}. Start a Glacier restore before downloading.";
            return false;
        }

        var destPath = Path.Combine(LocalDirectory, remoteObject.DisplayName);
        var job = new TransferJob
        {
            Direction = TransferDirection.Download,
            FileName = remoteObject.DisplayName,
            LocalPath = destPath,
            BucketName = remoteObject.BucketName,
            ObjectKey = remoteObject.Key,
            TotalBytes = remoteObject.SizeBytes
        };

        var rowVm = new TransferJobRowVm(job);
        Transfers.Insert(0, rowVm);
        RefreshActivityCounters();

        _ = Task.Run(async () =>
        {
            await _s3Service.DownloadFileAsync(Config, job, _ =>
            {
                EnqueueUi(() =>
                {
                    rowVm.SyncFromModel();
                    RefreshActivityCounters();
                });
            });

            if (job.State == TransferState.Completed)
            {
                EnqueueUi(async () => await LoadLocalDirectoryAsync(LocalDirectory));
            }
        });

        return true;
    }

    public async Task StartGlacierRestoreAsync(S3ObjectItem obj, GlacierRestoreTier tier, int retentionDays)
    {
        await _s3Service.StartRestoreAsync(Config, obj.BucketName, obj.Key, obj.StorageClass, tier, retentionDays);

        var requestedAt = DateTimeOffset.UtcNow;
        var expectedReadyAt = requestedAt + RestoreTierPolicy.EstimateRestoreDuration(obj.StorageClass, tier);
        var restoreInfo = new RestoreInfo(RestoreState.Restoring, null, "ongoing-request=\"true\"");

        var existing = GlacierRestores.FirstOrDefault(r => r.BucketName == obj.BucketName && r.ObjectKey == obj.Key);
        if (existing is not null)
        {
            GlacierRestores.Remove(existing);
        }

        var job = new GlacierRestoreJob
        {
            BucketName = obj.BucketName,
            ObjectKey = obj.Key,
            FileName = obj.DisplayName,
            SizeBytes = obj.SizeBytes,
            StorageClass = obj.StorageClass,
            Tier = tier,
            RetentionDays = retentionDays,
            RestoreInfo = restoreInfo,
            RequestedAtUtc = requestedAt,
            ExpectedReadyAtUtc = expectedReadyAt,
            LastPolledAtUtc = requestedAt,
            IsTierEstimated = false
        };

        GlacierRestores.Insert(0, new GlacierRestoreRowVm(job));
        SyncIndexedObjectRestore(obj.BucketName, obj.Key, restoreInfo);
        SaveLocalCache();

        RefreshActivityCounters();
        RefreshGlacierInfoBanner();
        RunFuzzySearch();
        await RefreshCurrentBucketAsync();
    }

    /// <summary>
    /// Polls live HeadObject status for every tracked Glacier restore job (both Restoring and Ready)
    /// so completion times, expiry dates, and expired copies stay accurate across restarts.
    /// </summary>
    public async Task PollTrackedGlacierRestoresAsync()
    {
        var tracked = GlacierRestores.ToList();
        if (tracked.Count == 0)
        {
            return;
        }

        var polledAny = false;
        foreach (var row in tracked)
        {
            try
            {
                var updated = await _s3Service.GetRestoreStatusAsync(
                    Config,
                    row.BucketName,
                    row.ObjectKey,
                    row.Model.StorageClass);
                row.Model.RestoreInfo = updated;
                row.Model.LastPolledAtUtc = DateTimeOffset.UtcNow;
                row.SyncFromModel();
                SyncIndexedObjectRestore(row.BucketName, row.ObjectKey, updated);
                polledAny = true;
            }
            catch
            {
                // Keep cached state if offline or transient error; next poll retries
                row.SyncFromModel();
            }
        }

        if (polledAny)
        {
            LastRestorePollUtc = DateTimeOffset.UtcNow;
            SaveLocalCache();
            RunFuzzySearch();
        }

        RefreshIndexAgeDisplay();
        RefreshActivityCounters();
    }

    public void RemoveGlacierRestore(GlacierRestoreRowVm row)
    {
        if (GlacierRestores.Remove(row))
        {
            SaveLocalCache();
            RefreshActivityCounters();
            RefreshGlacierInfoBanner();
        }
    }

    public void CancelTransfer(TransferJobRowVm row)
    {
        if (row.IsActive)
        {
            row.Model.Cancellation.Cancel();
        }
    }

    public void CancelAllTransfers()
    {
        foreach (var row in Transfers.Where(t => t.IsActive))
        {
            row.Model.Cancellation.Cancel();
        }

        RefreshActivityCounters();
    }

    /// <summary>
    /// Manually reindexes all S3 buckets, updates the persisted local cache and index timestamp,
    /// and discovers any ongoing or completed Glacier restores across all buckets.
    /// </summary>
    public async Task IndexAllBucketsAsync()
    {
        if (Buckets.Count == 0)
        {
            await LoadBucketsAsync();
        }

        IsIndexing = true;
        SearchMatchSummary = "Reindexing objects across all S3 buckets...";
        try
        {
            _indexedObjects.Clear();
            var bucketsIndexed = 0;
            foreach (var bucket in Buckets)
            {
                try
                {
                    var items = await _s3Service.ListAllObjectsInBucketAsync(Config, bucket.Name, maxObjects: 2000);
                    _indexedObjects.AddRange(items);
                    bucketsIndexed++;

                    foreach (var obj in items)
                    {
                        if (obj.StorageClass.RequiresRestore() &&
                            obj.RestoreInfo.State is RestoreState.Restoring or RestoreState.Ready)
                        {
                            TrackDiscoveredRestore(obj);
                        }
                    }
                }
                catch
                {
                    // Skip buckets where IAM denies ListBucket
                }
            }

            IndexedBucketCount = bucketsIndexed;
            IndexedObjectCount = _indexedObjects.Count;
            LastIndexedAtUtc = DateTimeOffset.UtcNow;

            SaveLocalCache();
            RefreshIndexAgeDisplay();
            RefreshActivityCounters();
            RunFuzzySearch();
        }
        finally
        {
            IsIndexing = false;
        }
    }

    public void RunFuzzySearch()
    {
        IEnumerable<S3ObjectItem> corpus = _indexedObjects.Count > 0
            ? _indexedObjects
            : S3Objects.Select(o => o.Model).Where(m => !m.IsPrefix);

        var allMatches = _fuzzySearch.Search(corpus, SearchQuery, SearchStorageFilter.All);
        AllMatchesCount = allMatches.Count;
        DeepArchiveMatchesCount = allMatches.Count(m => FuzzySearchEngine.MatchesFilter(m.Item, SearchStorageFilter.DeepArchive));
        RestoredReadyMatchesCount = allMatches.Count(m => FuzzySearchEngine.MatchesFilter(m.Item, SearchStorageFilter.RestoredReady));
        StandardMatchesCount = allMatches.Count(m => FuzzySearchEngine.MatchesFilter(m.Item, SearchStorageFilter.Standard));

        var visible = ActiveSearchFilter == SearchStorageFilter.All
            ? allMatches
            : allMatches.Where(m => FuzzySearchEngine.MatchesFilter(m.Item, ActiveSearchFilter)).ToList();

        SearchResults.Clear();
        foreach (var match in visible.Take(250))
        {
            SearchResults.Add(new SearchResultRowVm(match));
        }

        if (_indexedObjects.Count == 0 && LastIndexedAtUtc is null)
        {
            SearchMatchSummary = visible.Count == 0
                ? "No local index yet — click Reindex All Buckets to index your buckets."
                : $"{visible.Count:N0} objects in current bucket (click Reindex All Buckets to index all buckets)";
        }
        else if (string.IsNullOrWhiteSpace(SearchQuery))
        {
            SearchMatchSummary = $"{visible.Count:N0} objects indexed across {Math.Max(1, IndexedBucketCount)} bucket(s)";
        }
        else
        {
            SearchMatchSummary = $"{visible.Count:N0} matches for \"{SearchQuery.Trim()}\"";
        }
    }

    private void TrackDiscoveredRestore(S3ObjectItem obj)
    {
        var existing = GlacierRestores.FirstOrDefault(r => r.BucketName == obj.BucketName && r.ObjectKey == obj.Key);
        if (existing is not null)
        {
            existing.Model.RestoreInfo = obj.RestoreInfo;
            existing.Model.LastPolledAtUtc = DateTimeOffset.UtcNow;
            existing.SyncFromModel();
            SyncIndexedObjectRestore(obj.BucketName, obj.Key, obj.RestoreInfo);
            return;
        }

        var now = DateTimeOffset.UtcNow;
        var defaultTier = GlacierRestoreTier.Standard;
        var job = new GlacierRestoreJob
        {
            BucketName = obj.BucketName,
            ObjectKey = obj.Key,
            FileName = obj.DisplayName,
            SizeBytes = obj.SizeBytes,
            StorageClass = obj.StorageClass,
            Tier = defaultTier,
            RetentionDays = 7,
            RestoreInfo = obj.RestoreInfo,
            RequestedAtUtc = now,
            ExpectedReadyAtUtc = obj.RestoreInfo.State == RestoreState.Restoring
                ? now + RestoreTierPolicy.EstimateRestoreDuration(obj.StorageClass, defaultTier)
                : null,
            LastPolledAtUtc = now,
            IsTierEstimated = true
        };
        GlacierRestores.Insert(0, new GlacierRestoreRowVm(job));
        SyncIndexedObjectRestore(obj.BucketName, obj.Key, obj.RestoreInfo);
    }

    private void SyncIndexedObjectRestore(string bucketName, string key, RestoreInfo restoreInfo)
    {
        for (var i = 0; i < _indexedObjects.Count; i++)
        {
            if (string.Equals(_indexedObjects[i].BucketName, bucketName, StringComparison.OrdinalIgnoreCase) &&
                string.Equals(_indexedObjects[i].Key, key, StringComparison.Ordinal))
            {
                _indexedObjects[i] = _indexedObjects[i] with { RestoreInfo = restoreInfo };
                break;
            }
        }
    }

    private void RebuildS3Breadcrumbs()
    {
        S3Breadcrumbs.Clear();
        if (SelectedBucket is null)
        {
            return;
        }

        S3Breadcrumbs.Add(new BreadcrumbSegment($"s3://{SelectedBucket.Name}", string.Empty));
        if (string.IsNullOrEmpty(CurrentPrefix))
        {
            return;
        }

        var running = string.Empty;
        foreach (var seg in CurrentPrefix.Split('/', StringSplitOptions.RemoveEmptyEntries))
        {
            running = string.IsNullOrEmpty(running) ? $"{seg}/" : $"{running}{seg}/";
            S3Breadcrumbs.Add(new BreadcrumbSegment(seg, running));
        }
    }

    private void RefreshGlacierInfoBanner()
    {
        var restoring = GlacierRestores.Where(g => g.IsRestoring).ToList();
        var ready = GlacierRestores.Where(g => g.IsReady).ToList();

        if (restoring.Count > 0)
        {
            var first = restoring[0];
            var readySuffix = ready.Count > 0 ? $" · {ready.Count} ready to download" : string.Empty;
            GlacierInfoBannerMessage = restoring.Count == 1
                ? $"Glacier restore in progress for {first.FileName} ({first.ExpectedAvailabilityText}){readySuffix}"
                : $"{restoring.Count} Glacier restores in progress — next: {first.FileName} ({first.ExpectedAvailabilityText}){readySuffix}";
        }
        else if (ready.Count > 0)
        {
            var first = ready[0];
            GlacierInfoBannerMessage = ready.Count == 1
                ? $"Restored file ready to download: {first.FileName} ({first.ExpectedAvailabilityText})"
                : $"{ready.Count} restored Glacier files ready to download — {first.FileName} ({first.ExpectedAvailabilityText})";
        }
        else
        {
            GlacierInfoBannerMessage = null;
        }
    }

    private void RefreshActivityCounters()
    {
        var activeTransfers = Transfers.Where(t => t.IsActive).ToList();
        ActiveTransferCount = activeTransfers.Count;
        ActiveGlacierRestoreCount = GlacierRestores.Count(g => g.IsRestoring);
        ReadyGlacierRestoreCount = GlacierRestores.Count(g => g.IsReady);
        TrackedGlacierCount = ActiveGlacierRestoreCount + ReadyGlacierRestoreCount;
        TotalActivityBadgeCount = ActiveTransferCount + TrackedGlacierCount;

        var totalSpeed = activeTransfers.Sum(t => t.Model.SpeedBytesPerSecond);
        AggregateSpeedText = FormattingHelpers.FormatSpeed(totalSpeed);

        if (ActiveTransferCount == 0 && ActiveGlacierRestoreCount == 0 && ReadyGlacierRestoreCount == 0)
        {
            FooterTransferSummary = "Idle · Ready for uploads, downloads, and Glacier restores";
        }
        else
        {
            var parts = new List<string>();
            if (ActiveTransferCount > 0)
            {
                parts.Add($"{ActiveTransferCount} active transfer(s) · {AggregateSpeedText}");
            }
            if (ActiveGlacierRestoreCount > 0)
            {
                parts.Add($"{ActiveGlacierRestoreCount} restoring");
            }
            if (ReadyGlacierRestoreCount > 0)
            {
                parts.Add($"{ReadyGlacierRestoreCount} ready to download");
            }

            FooterTransferSummary = string.Join(" · ", parts);
        }
    }

    private void UpdateActiveProfileBadge()
    {
        ActiveProfileBadge = Config.AuthSource == AwsAuthSource.ExplicitKeys
            ? $"IAM · {Config.Region}"
            : Config.ActiveProfileName;
    }

    private void EnqueueUi(Action action)
    {
        if (_dispatcherQueue is null)
        {
            action();
            return;
        }

        _dispatcherQueue.TryEnqueue(() => action());
    }
}
