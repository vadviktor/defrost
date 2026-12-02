using Defrost.App.ViewModels;
using Defrost.Core.Services;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Controls.Primitives;

namespace Defrost.App.Views;

public sealed partial class SearchPage : Page
{
    public MainViewModel ViewModel => App.ViewModel;

    public SearchPage()
    {
        InitializeComponent();
        Loaded += (_, _) =>
        {
            ViewModel.RefreshIndexAgeDisplay();
            ViewModel.RunFuzzySearch();
            UpdateFilterPillLabels();
            SearchInputBox.Focus(FocusState.Programmatic);
        };
    }

    private void UpdateFilterPillLabels()
    {
        AllMatchesPill.Content = $"All Matches ({ViewModel.AllMatchesCount})";
        DeepArchivePill.Content = $"DEEP_ARCHIVE ({ViewModel.DeepArchiveMatchesCount})";
        RestoredReadyPill.Content = $"Restored / Ready ({ViewModel.RestoredReadyMatchesCount})";
        StandardPill.Content = $"STANDARD ({ViewModel.StandardMatchesCount})";
    }

    private void OnSearchTextChanged(AutoSuggestBox sender, AutoSuggestBoxTextChangedEventArgs args)
    {
        ViewModel.SearchQuery = sender.Text;
        ViewModel.RunFuzzySearch();
        UpdateFilterPillLabels();
    }

    private void OnFilterPillClick(object sender, RoutedEventArgs e)
    {
        if (sender is ToggleButton btn && btn.Tag is string tag)
        {
            ViewModel.ActiveSearchFilter = tag switch
            {
                "DeepArchive" => SearchStorageFilter.DeepArchive,
                "RestoredReady" => SearchStorageFilter.RestoredReady,
                "Standard" => SearchStorageFilter.Standard,
                _ => SearchStorageFilter.All
            };

            AllMatchesPill.IsChecked = tag == "All";
            DeepArchivePill.IsChecked = tag == "DeepArchive";
            RestoredReadyPill.IsChecked = tag == "RestoredReady";
            StandardPill.IsChecked = tag == "Standard";

            ViewModel.RunFuzzySearch();
            UpdateFilterPillLabels();
        }
    }

    private async void OnIndexAllBucketsClick(object sender, RoutedEventArgs e)
    {
        ReindexButton.IsEnabled = false;
        try
        {
            await ViewModel.IndexAllBucketsAsync();
            UpdateFilterPillLabels();
        }
        finally
        {
            ReindexButton.IsEnabled = true;
        }
    }

    private void OnResultSelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        var selected = ResultsListView.SelectedItem as SearchResultRowVm;
        DownloadSelectedButton.IsEnabled = selected is not null;
        RestoreSelectedButton.IsEnabled = selected is not null && selected.Model.CanStartRestore;
    }

    private async void OnDownloadSelectedClick(object sender, RoutedEventArgs e)
    {
        if (ResultsListView.SelectedItem is not SearchResultRowVm row)
        {
            return;
        }

        if (!ViewModel.TryStartDownload(row.Model, out var reason))
        {
            var dlg = new ContentDialog
            {
                XamlRoot = XamlRoot,
                Title = "Object Requires Glacier Restore",
                Content = reason ?? "Restore this object before downloading.",
                CloseButtonText = "Close"
            };
            await dlg.ShowAsync();
        }
    }

    private async void OnRestoreSelectedClick(object sender, RoutedEventArgs e)
    {
        if (ResultsListView.SelectedItem is not SearchResultRowVm row || !row.Model.CanStartRestore)
        {
            return;
        }

        var dlg = new GlacierRestoreDialog(row.Model) { XamlRoot = XamlRoot };
        if (await dlg.ShowAsync() == ContentDialogResult.Primary)
        {
            await ViewModel.StartGlacierRestoreAsync(row.Model, dlg.SelectedTier, dlg.RetentionDays);
        }
    }
}
