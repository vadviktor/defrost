using System.Collections.Specialized;
using Defrost.App.ViewModels;
using Defrost.Core.Models;
using Microsoft.UI.Windowing;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Sentry;
using Windows.Graphics;
using WinRT.Interop;

namespace Defrost.App.Views;

public sealed partial class MainWindow : Window
{
    public MainViewModel ViewModel { get; }

    private InfoBadge? _glacierBadge;
    private InfoBadge? _transferBadge;
    private bool _sidebarRebuildScheduled;

    public MainWindow(MainViewModel viewModel)
    {
        InitializeComponent();
        ViewModel = viewModel;
        ViewModel.AttachDispatcher(DispatcherQueue);

        Title = "Defrost";
        ExtendsContentIntoTitleBar = true;
        SetTitleBar(AppTitleBar);

        ConfigureWindowSize();
        ApplyTheme(ViewModel.IsDarkTheme);

        ViewModel.ThemeChanged += (_, isDark) => ApplyTheme(isDark);
        ViewModel.DiscoveredProfiles.CollectionChanged += OnSidebarSourceChanged;
        ViewModel.Buckets.CollectionChanged += OnSidebarSourceChanged;
        ViewModel.PropertyChanged += (_, args) =>
        {
            if (args.PropertyName is nameof(MainViewModel.TrackedGlacierCount) or nameof(MainViewModel.ActiveTransferCount))
            {
                UpdateActivityBadges();
            }
        };

        RebuildNavigationItems();
        ContentFrame.Navigate(typeof(BrowserPage));

        Activated += OnFirstActivated;
    }

    private bool _initialized;

    private async void OnFirstActivated(object sender, WindowActivatedEventArgs args)
    {
        if (_initialized)
        {
            return;
        }

        _initialized = true;
        try
        {
            await ViewModel.InitializeAsync();
        }
        catch (Exception ex)
        {
            SentrySdk.CaptureException(ex);
            ViewModel.ErrorBannerMessage = $"Startup error: {ex.Message}";
        }
    }

    private void ConfigureWindowSize()
    {
        var hwnd = WindowNative.GetWindowHandle(this);
        var windowId = Microsoft.UI.Win32Interop.GetWindowIdFromWindow(hwnd);
        var appWindow = AppWindow.GetFromWindowId(windowId);
        appWindow.Resize(new SizeInt32(1340, 880));

        var iconPath = Path.Combine(AppContext.BaseDirectory, "Assets", "Defrost.ico");
        if (File.Exists(iconPath))
        {
            appWindow.SetIcon(iconPath);
        }
    }

    private void ApplyTheme(bool isDark)
    {
        RootGrid.RequestedTheme = isDark ? ElementTheme.Dark : ElementTheme.Light;
        ThemeToggleIcon.Glyph = isDark ? "\uE706" : "\uE708"; // Sun in dark mode, Moon in light mode
    }

    private void OnSidebarSourceChanged(object? sender, NotifyCollectionChangedEventArgs e)
    {
        ScheduleRebuildNavigationItems();
    }

    private void ScheduleRebuildNavigationItems()
    {
        if (_sidebarRebuildScheduled)
        {
            return;
        }

        _sidebarRebuildScheduled = true;
        DispatcherQueue.TryEnqueue(() =>
        {
            _sidebarRebuildScheduled = false;
            RebuildNavigationItems();
        });
    }

    private void RebuildNavigationItems()
    {
        // Detach selection and old badges before clearing to avoid WinUI visual-tree re-parenting crashes
        MainNavView.SelectedItem = null;
        foreach (var item in MainNavView.MenuItems)
        {
            if (item is NavigationViewItem navItem && navItem.InfoBadge is not null)
            {
                navItem.InfoBadge = null;
            }
        }

        MainNavView.MenuItems.Clear();

        // Section 1: Profiles
        MainNavView.MenuItems.Add(new NavigationViewItemHeader { Content = "Profiles" });
        if (ViewModel.DiscoveredProfiles.Count == 0)
        {
            MainNavView.MenuItems.Add(new NavigationViewItem
            {
                Content = "Configure AWS Profile...",
                Tag = "settings",
                Icon = new FontIcon { Glyph = "\uE8D7" }
            });
        }
        else
        {
            foreach (var profile in ViewModel.DiscoveredProfiles)
            {
                MainNavView.MenuItems.Add(new NavigationViewItem
                {
                    Content = profile.Name,
                    Tag = profile,
                    Icon = new FontIcon { Glyph = "\uE8D7" }
                });
            }
        }

        // Section 2: S3 Buckets
        MainNavView.MenuItems.Add(new NavigationViewItemHeader { Content = "S3 Buckets" });
        MainNavView.MenuItems.Add(new NavigationViewItem
        {
            Content = "Search All Buckets",
            Tag = "search",
            Icon = new FontIcon { Glyph = "\uE721" }
        });

        foreach (var bucket in ViewModel.Buckets)
        {
            MainNavView.MenuItems.Add(new NavigationViewItem
            {
                Content = bucket.Name,
                Tag = bucket,
                Icon = new FontIcon { Glyph = "\uE753" }
            });
        }

        // Section 3: Activity (create fresh InfoBadge instances each rebuild)
        _glacierBadge = new InfoBadge();
        _transferBadge = new InfoBadge();

        MainNavView.MenuItems.Add(new NavigationViewItemHeader { Content = "Activity" });
        MainNavView.MenuItems.Add(new NavigationViewItem
        {
            Content = "Glacier Restores",
            Tag = "glacier",
            Icon = new FontIcon { Glyph = "\uE9CA" },
            InfoBadge = _glacierBadge
        });
        MainNavView.MenuItems.Add(new NavigationViewItem
        {
            Content = "Transfer Queue",
            Tag = "transfers",
            Icon = new FontIcon { Glyph = "\uE8AB" },
            InfoBadge = _transferBadge
        });

        UpdateActivityBadges();
    }

    private void UpdateActivityBadges()
    {
        if (_glacierBadge is not null)
        {
            _glacierBadge.Value = ViewModel.TrackedGlacierCount;
            _glacierBadge.Visibility = ViewModel.TrackedGlacierCount > 0 ? Visibility.Visible : Visibility.Collapsed;
        }

        if (_transferBadge is not null)
        {
            _transferBadge.Value = ViewModel.ActiveTransferCount;
            _transferBadge.Visibility = ViewModel.ActiveTransferCount > 0 ? Visibility.Visible : Visibility.Collapsed;
        }
    }

    private async void OnNavItemInvoked(NavigationView sender, NavigationViewItemInvokedEventArgs args)
    {
        try
        {
            if (args.InvokedItemContainer?.Tag is string tag)
            {
                switch (tag)
                {
                    case "search":
                        NavigateToSearch();
                        break;
                    case "settings":
                        NavigateToSettings();
                        break;
                    case "glacier":
                        await OpenTransfersModalAsync("Glacier");
                        break;
                    case "transfers":
                        await OpenTransfersModalAsync("All");
                        break;
                }

                return;
            }

            if (args.InvokedItemContainer?.Tag is AwsProfileEntry profile)
            {
                if (ContentFrame.CurrentSourcePageType != typeof(BrowserPage))
                {
                    ContentFrame.Navigate(typeof(BrowserPage));
                }

                await ViewModel.SwitchProfileAsync(profile);
                return;
            }

            if (args.InvokedItemContainer?.Tag is S3BucketItem bucket)
            {
                if (ContentFrame.CurrentSourcePageType != typeof(BrowserPage))
                {
                    ContentFrame.Navigate(typeof(BrowserPage));
                }

                await ViewModel.SelectBucketAsync(bucket, string.Empty);
            }
        }
        catch (Exception ex)
        {
            SentrySdk.CaptureException(ex);
            ViewModel.ErrorBannerMessage = $"Navigation error: {ex.Message}";
        }
    }

    public void NavigateToSearch()
    {
        if (ContentFrame.CurrentSourcePageType != typeof(SearchPage))
        {
            ContentFrame.Navigate(typeof(SearchPage));
        }
    }

    public void NavigateToSettings()
    {
        if (ContentFrame.CurrentSourcePageType != typeof(SettingsPage))
        {
            ContentFrame.Navigate(typeof(SettingsPage));
        }
    }

    private async Task OpenTransfersModalAsync(string initialFilter = "All")
    {
        var dialog = new TransfersDialog(ViewModel, initialFilter)
        {
            XamlRoot = RootGrid.XamlRoot
        };
        await dialog.ShowAsync();
    }

    private void OnSettingsNavTapped(object sender, TappedRoutedEventArgs e) => NavigateToSettings();

    private void OnQuickSearchClick(object sender, RoutedEventArgs e) => NavigateToSearch();

    private void OnThemeToggleClick(object sender, RoutedEventArgs e) => ViewModel.ToggleTheme();

    private async void OnInstallUpdateFromBannerClick(object sender, RoutedEventArgs e)
    {
        await ViewModel.DownloadAndInstallUpdateAsync();
    }

    private void OnCtrlFInvoked(KeyboardAccelerator sender, KeyboardAcceleratorInvokedEventArgs args)
    {
        NavigateToSearch();
        args.Handled = true;
    }

    private async void OnF5Invoked(KeyboardAccelerator sender, KeyboardAcceleratorInvokedEventArgs args)
    {
        await ViewModel.LoadLocalDirectoryAsync(ViewModel.LocalDirectory);
        await ViewModel.RefreshCurrentBucketAsync();
        args.Handled = true;
    }
}
