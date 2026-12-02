using Defrost.App.ViewModels;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Windows.Storage.Pickers;
using WinRT.Interop;

namespace Defrost.App.Views;

public sealed partial class BrowserPage : Page
{
    public MainViewModel ViewModel => App.ViewModel;

    public BrowserPage()
    {
        InitializeComponent();
        UpdateActionButtons();
    }

    private void UpdateActionButtons()
    {
        var selectedS3 = S3ObjectsListView.SelectedItem as S3ObjectRowVm;
        DownloadButton.IsEnabled = selectedS3 is not null && !selectedS3.IsPrefix;
        RestoreButton.IsEnabled = selectedS3 is not null && selectedS3.CanRestore;
    }

    private void OnS3SelectionChanged(object sender, SelectionChangedEventArgs e) => UpdateActionButtons();

    private void OnUploadClick(object sender, RoutedEventArgs e)
    {
        if (LocalFilesListView.SelectedItem is LocalFileRowVm localRow && !localRow.IsDirectory)
        {
            ViewModel.StartUpload(localRow.Model);
        }
        else
        {
            ViewModel.ErrorBannerMessage = "Select a local file on the left pane (and an S3 bucket on the right) before uploading.";
        }
    }

    private async void OnDownloadClick(object sender, RoutedEventArgs e)
    {
        if (S3ObjectsListView.SelectedItem is not S3ObjectRowVm remoteRow)
        {
            return;
        }

        if (!ViewModel.TryStartDownload(remoteRow.Model, out var reason))
        {
            var dlg = new ContentDialog
            {
                XamlRoot = XamlRoot,
                Title = "Object Requires Glacier Restore",
                Content = reason ?? "This object cannot be downloaded until restored.",
                PrimaryButtonText = remoteRow.CanRestore ? "Configure Restore" : null,
                CloseButtonText = "Close"
            };
            var result = await dlg.ShowAsync();
            if (result == ContentDialogResult.Primary && remoteRow.CanRestore)
            {
                await ShowRestoreDialogAsync(remoteRow);
            }
        }
    }

    private async void OnRestoreClick(object sender, RoutedEventArgs e)
    {
        if (S3ObjectsListView.SelectedItem is S3ObjectRowVm remoteRow && remoteRow.CanRestore)
        {
            await ShowRestoreDialogAsync(remoteRow);
        }
    }

    private async Task ShowRestoreDialogAsync(S3ObjectRowVm remoteRow)
    {
        var dialog = new GlacierRestoreDialog(remoteRow.Model)
        {
            XamlRoot = XamlRoot
        };

        var result = await dialog.ShowAsync();
        if (result == ContentDialogResult.Primary)
        {
            try
            {
                await ViewModel.StartGlacierRestoreAsync(remoteRow.Model, dialog.SelectedTier, dialog.RetentionDays);
            }
            catch (Exception ex)
            {
                ViewModel.ErrorBannerMessage = $"Failed to initiate Glacier restore: {ex.Message}";
            }
        }
    }

    private async void OnRefreshClick(object sender, RoutedEventArgs e)
    {
        await ViewModel.LoadLocalDirectoryAsync(ViewModel.LocalDirectory);
        await ViewModel.RefreshCurrentBucketAsync();
    }

    private async void OnOpenTransfersClick(object sender, RoutedEventArgs e)
    {
        var dialog = new TransfersDialog(ViewModel, "All")
        {
            XamlRoot = XamlRoot
        };
        await dialog.ShowAsync();
    }

    private async void OnOpenGlacierRestoresClick(object sender, RoutedEventArgs e)
    {
        var dialog = new TransfersDialog(ViewModel, "Glacier")
        {
            XamlRoot = XamlRoot
        };
        await dialog.ShowAsync();
    }

    private async void OnLocalUpClick(object sender, RoutedEventArgs e) => await ViewModel.NavigateLocalUpAsync();

    private async void OnBrowseLocalFolderClick(object sender, RoutedEventArgs e)
    {
        if (App.MainAppWindow is null)
        {
            return;
        }

        var picker = new FolderPicker();
        picker.FileTypeFilter.Add("*");
        var hwnd = WindowNative.GetWindowHandle(App.MainAppWindow);
        InitializeWithWindow.Initialize(picker, hwnd);

        var folder = await picker.PickSingleFolderAsync();
        if (folder is not null)
        {
            await ViewModel.LoadLocalDirectoryAsync(folder.Path);
        }
    }

    private async void OnLocalBreadcrumbClicked(BreadcrumbBar sender, BreadcrumbBarItemClickedEventArgs args)
    {
        if (args.Item is BreadcrumbSegment seg)
        {
            await ViewModel.LoadLocalDirectoryAsync(seg.TargetPath);
        }
    }

    private async void OnLocalItemDoubleTapped(object sender, DoubleTappedRoutedEventArgs e)
    {
        if (LocalFilesListView.SelectedItem is LocalFileRowVm row && row.IsDirectory)
        {
            await ViewModel.LoadLocalDirectoryAsync(row.Model.FullPath);
        }
    }

    private async void OnS3UpClick(object sender, RoutedEventArgs e) => await ViewModel.NavigateS3UpAsync();

    private async void OnS3BreadcrumbClicked(BreadcrumbBar sender, BreadcrumbBarItemClickedEventArgs args)
    {
        if (args.Item is BreadcrumbSegment seg && ViewModel.SelectedBucket is not null)
        {
            await ViewModel.SelectBucketAsync(ViewModel.SelectedBucket, seg.TargetPath);
        }
    }

    private async void OnS3ItemDoubleTapped(object sender, DoubleTappedRoutedEventArgs e)
    {
        if (S3ObjectsListView.SelectedItem is S3ObjectRowVm row && row.IsPrefix && ViewModel.SelectedBucket is not null)
        {
            await ViewModel.SelectBucketAsync(ViewModel.SelectedBucket, row.Key);
        }
    }

    private void OnOpenSettingsFromBannerClick(object sender, RoutedEventArgs e)
    {
        if (App.MainAppWindow is MainWindow mw)
        {
            mw.NavigateToSettings();
        }
    }
}
