using Defrost.Core.Models;
using Defrost.Core.Services;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;

namespace Defrost.App.Views;

public sealed partial class GlacierRestoreDialog : ContentDialog
{
    private readonly S3ObjectItem _targetObject;
    private int _retentionDays = 7;

    public GlacierRestoreTier SelectedTier { get; private set; } = GlacierRestoreTier.Standard;
    public int RetentionDays => _retentionDays;

    public GlacierRestoreDialog(S3ObjectItem targetObject)
    {
        InitializeComponent();
        _targetObject = targetObject;

        ObjectUriText.Text = targetObject.S3Uri;
        ObjectSizeText.Text = FormattingHelpers.FormatBytes(targetObject.SizeBytes);

        ConfigureTierOptions();
        StandardTierRadio.IsChecked = true;
        UpdateSummary();
    }

    private void ConfigureTierOptions()
    {
        var options = RestoreTierPolicy.GetTierOptions(_targetObject.StorageClass);

        var standard = options.First(o => o.Tier == GlacierRestoreTier.Standard);
        StandardTitleText.Text = standard.Title;
        StandardDescText.Text = standard.Description;
        StandardPriceText.Text = standard.PricePerGbUsd is decimal sp ? $"${sp:0.####} / GB" : "N/A";
        StandardTierRadio.IsEnabled = standard.IsSupported;

        var bulk = options.First(o => o.Tier == GlacierRestoreTier.Bulk);
        BulkTitleText.Text = bulk.Title;
        BulkDescText.Text = bulk.Description;
        BulkPriceText.Text = bulk.PricePerGbUsd is decimal bp ? $"${bp:0.####} / GB" : "N/A";
        BulkTierRadio.IsEnabled = bulk.IsSupported;

        var expedited = options.First(o => o.Tier == GlacierRestoreTier.Expedited);
        ExpeditedTitleText.Text = expedited.Title;
        ExpeditedDescText.Text = expedited.Description;
        ExpeditedPriceText.Text = expedited.PricePerGbUsd is decimal ep ? $"${ep:0.####} / GB" : "N/A";
        ExpeditedTierRadio.IsEnabled = expedited.IsSupported;
        ExpeditedBorder.Opacity = expedited.IsSupported ? 1.0 : 0.6;
    }

    private void OnTierChanged(object sender, RoutedEventArgs e)
    {
        if (StandardTierRadio.IsChecked == true)
        {
            SelectedTier = GlacierRestoreTier.Standard;
        }
        else if (BulkTierRadio.IsChecked == true)
        {
            SelectedTier = GlacierRestoreTier.Bulk;
        }
        else if (ExpeditedTierRadio.IsChecked == true && ExpeditedTierRadio.IsEnabled)
        {
            SelectedTier = GlacierRestoreTier.Expedited;
        }

        UpdateSummary();
    }

    private void OnDecrementDaysClick(object sender, RoutedEventArgs e) => SetRetentionDays(_retentionDays - 1);

    private void OnIncrementDaysClick(object sender, RoutedEventArgs e) => SetRetentionDays(_retentionDays + 1);

    private void OnPresetDaysClick(object sender, RoutedEventArgs e)
    {
        if (sender is Button btn && btn.Tag is string s && int.TryParse(s, out var days))
        {
            SetRetentionDays(days);
        }
    }

    private void OnRetentionDaysTextChanged(object sender, TextChangedEventArgs e)
    {
        if (int.TryParse(RetentionDaysBox.Text, out var parsed))
        {
            _retentionDays = Math.Clamp(parsed, RestoreTierPolicy.MinRetentionDays, RestoreTierPolicy.MaxRetentionDays);
            UpdateSummary();
        }
    }

    private void SetRetentionDays(int days)
    {
        _retentionDays = Math.Clamp(days, RestoreTierPolicy.MinRetentionDays, RestoreTierPolicy.MaxRetentionDays);
        RetentionDaysBox.Text = _retentionDays.ToString();
        UpdateSummary();
    }

    private void UpdateSummary()
    {
        if (SummaryText is null || CostEstimateText is null)
        {
            return;
        }

        var options = RestoreTierPolicy.GetTierOptions(_targetObject.StorageClass);
        var active = options.First(o => o.Tier == SelectedTier);
        var dayUnit = _retentionDays == 1 ? "day" : "days";
        SummaryText.Text = $"{active.Tier} ({active.WindowLabel}) · Temporary copy kept for {_retentionDays} {dayUnit}";

        var estimate = RestoreTierPolicy.EstimateRetrievalCostUsd(_targetObject.StorageClass, SelectedTier, _targetObject.SizeBytes);
        CostEstimateText.Text = FormattingHelpers.FormatUsdEstimate(estimate);
    }

    private void OnPrimaryButtonClick(ContentDialog sender, ContentDialogButtonClickEventArgs args)
    {
        if (!RestoreTierPolicy.IsTierAllowed(_targetObject.StorageClass, SelectedTier) ||
            _retentionDays < RestoreTierPolicy.MinRetentionDays)
        {
            args.Cancel = true;
        }
    }
}
