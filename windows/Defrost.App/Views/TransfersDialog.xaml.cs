using Defrost.App.ViewModels;
using Defrost.Core.Models;
using Defrost.Core.Services;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Controls.Primitives;

namespace Defrost.App.Views;

public sealed partial class TransfersDialog : ContentDialog
{
    private readonly MainViewModel _vm;
    private string _activeFilter = "All";

    public TransfersDialog(MainViewModel viewModel, string initialFilter = "All")
    {
        InitializeComponent();
        _vm = viewModel;
        _activeFilter = initialFilter;
        FilterAllButton.IsChecked = _activeFilter == "All";
        FilterUploadsButton.IsChecked = _activeFilter == "Uploads";
        FilterDownloadsButton.IsChecked = _activeFilter == "Downloads";
        FilterGlacierButton.IsChecked = _activeFilter == "Glacier";
        _vm.RefreshIndexAgeDisplay();
        RefreshView();
    }

    private void RefreshView()
    {
        var uploads = _vm.Transfers.Where(t => t.Direction == TransferDirection.Upload).ToList();
        var downloads = _vm.Transfers.Where(t => t.Direction == TransferDirection.Download).ToList();
        var glacier = _vm.GlacierRestores.ToList();

        UploadsItemsControl.ItemsSource = uploads;
        DownloadsItemsControl.ItemsSource = downloads;
        GlacierItemsControl.ItemsSource = glacier;

        EmptyUploadsText.Visibility = uploads.Count == 0 ? Visibility.Visible : Visibility.Collapsed;
        EmptyDownloadsText.Visibility = downloads.Count == 0 ? Visibility.Visible : Visibility.Collapsed;
        EmptyGlacierText.Visibility = glacier.Count == 0 ? Visibility.Visible : Visibility.Collapsed;

        var total = uploads.Count + downloads.Count + glacier.Count;
        TotalCountBadge.Text = total.ToString();
        var bucketPrefix = _vm.SelectedBucket is not null ? $"s3://{_vm.SelectedBucket.Name} · " : string.Empty;
        HeaderSubtitleText.Text = $"{bucketPrefix}{uploads.Count} uploads · {downloads.Count} downloads · {glacier.Count} Glacier jobs";

        FilterUploadsButton.Content = $"Uploads ({uploads.Count})";
        FilterDownloadsButton.Content = $"Downloads ({downloads.Count})";
        FilterGlacierButton.Content = $"Glacier ({glacier.Count})";

        var uploadSpeed = uploads.Where(u => u.IsActive).Sum(u => u.Model.SpeedBytesPerSecond);
        var downloadSpeed = downloads.Where(d => d.IsActive).Sum(d => d.Model.SpeedBytesPerSecond);
        UploadSpeedSummary.Text = $"Aggregate speed: {FormattingHelpers.FormatSpeed(uploadSpeed)}";
        DownloadSpeedSummary.Text = FormattingHelpers.FormatSpeed(downloadSpeed);

        var restoringCount = glacier.Count(g => g.IsRestoring);
        var readyCount = glacier.Count(g => g.IsReady);
        GlacierSummaryText.Text = $"{restoringCount} restoring · {readyCount} ready to download";
        PollingFooterText.Text = _vm.LastRestorePollLabel;

        CancelAllButton.IsEnabled = _vm.Transfers.Any(t => t.IsActive);

        UploadsSection.Visibility = _activeFilter is "All" or "Uploads" ? Visibility.Visible : Visibility.Collapsed;
        DownloadsSection.Visibility = _activeFilter is "All" or "Downloads" ? Visibility.Visible : Visibility.Collapsed;
        GlacierSection.Visibility = _activeFilter is "All" or "Glacier" ? Visibility.Visible : Visibility.Collapsed;
    }

    private void OnFilterClick(object sender, RoutedEventArgs e)
    {
        if (sender is ToggleButton clicked && clicked.Tag is string tag)
        {
            _activeFilter = tag;
            FilterAllButton.IsChecked = tag == "All";
            FilterUploadsButton.IsChecked = tag == "Uploads";
            FilterDownloadsButton.IsChecked = tag == "Downloads";
            FilterGlacierButton.IsChecked = tag == "Glacier";
            RefreshView();
        }
    }

    private void OnCancelSingleTransferClick(object sender, RoutedEventArgs e)
    {
        if (sender is Button btn && btn.Tag is TransferJobRowVm row)
        {
            _vm.CancelTransfer(row);
            RefreshView();
        }
    }

    private void OnCancelAllClick(object sender, RoutedEventArgs e)
    {
        _vm.CancelAllTransfers();
        RefreshView();
    }

    private async void OnPollNowClick(object sender, RoutedEventArgs e)
    {
        PollNowButton.IsEnabled = false;
        try
        {
            await _vm.PollTrackedGlacierRestoresAsync();
            RefreshView();
        }
        finally
        {
            PollNowButton.IsEnabled = true;
        }
    }

    private void OnRemoveRestoreClick(object sender, RoutedEventArgs e)
    {
        if (sender is Button btn && btn.Tag is GlacierRestoreRowVm row)
        {
            _vm.RemoveGlacierRestore(row);
            RefreshView();
        }
    }

    private void OnDownloadRestoredClick(object sender, RoutedEventArgs e)
    {
        if (sender is Button btn && btn.Tag is GlacierRestoreRowVm row)
        {
            var s3Obj = new S3ObjectItem(
                row.BucketName,
                row.ObjectKey,
                row.FileName,
                IsPrefix: false,
                row.Model.SizeBytes,
                LastModified: null,
                row.Model.StorageClass,
                row.Model.RestoreInfo);
            _vm.TryStartDownload(s3Obj, out _);
            RefreshView();
        }
    }
}
