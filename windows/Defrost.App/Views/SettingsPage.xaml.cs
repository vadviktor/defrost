using Defrost.App.ViewModels;
using Defrost.Core.Models;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Controls.Primitives;
using Microsoft.UI.Xaml.Media;

namespace Defrost.App.Views;

public sealed partial class SettingsPage : Page
{
    public MainViewModel ViewModel => App.ViewModel;

    private AwsAuthSource _selectedAuthSource;

    public SettingsPage()
    {
        InitializeComponent();
        Loaded += (_, _) => LoadFromConfig();
    }

    private void LoadFromConfig()
    {
        var cfg = ViewModel.Config;
        _selectedAuthSource = cfg.AuthSource;
        SyncAuthSourceUi();

        var match = ViewModel.DiscoveredProfiles.FirstOrDefault(
            p => string.Equals(p.Name, cfg.ActiveProfileName, StringComparison.OrdinalIgnoreCase));
        if (match is not null)
        {
            ProfileComboBox.SelectedItem = match;
        }
        else if (ViewModel.DiscoveredProfiles.Count > 0)
        {
            ProfileComboBox.SelectedIndex = 0;
        }

        AccessKeyIdBox.Text = cfg.AccessKeyId;
        SecretKeyBox.Password = cfg.SecretAccessKey;
        SessionTokenBox.Password = cfg.SessionToken;
        RegionComboBox.Text = string.IsNullOrWhiteSpace(cfg.Region) ? "us-west-2" : cfg.Region;
        CustomEndpointBox.Text = cfg.CustomServiceUrl;
        AutoCheckUpdatesCheckBox.IsChecked = cfg.AutoCheckUpdates;
        IncludePrereleasesCheckBox.IsChecked = cfg.IncludePrereleases;
        GitHubUpdateTokenBox.Password = cfg.GitHubUpdateToken;
    }

    private void SyncAuthSourceUi()
    {
        var isProfile = _selectedAuthSource == AwsAuthSource.Profile;
        ProfileModeButton.IsChecked = isProfile;
        ExplicitKeysModeButton.IsChecked = !isProfile;
        AwsProfileCard.Opacity = isProfile ? 1.0 : 0.65;
        ExplicitKeysCard.Opacity = isProfile ? 0.65 : 1.0;
    }

    private void OnAuthSourceClick(object sender, RoutedEventArgs e)
    {
        if (sender is ToggleButton btn && btn.Tag is string tag)
        {
            _selectedAuthSource = tag == "ExplicitKeys" ? AwsAuthSource.ExplicitKeys : AwsAuthSource.Profile;
            SyncAuthSourceUi();
        }
    }

    private void OnReloadProfilesClick(object sender, RoutedEventArgs e)
    {
        ViewModel.ReloadDiscoveredProfiles();
        LoadFromConfig();
    }

    private AwsProfileConfig BuildCandidateConfig()
    {
        var selectedProfile = ProfileComboBox.SelectedItem as AwsProfileEntry;
        var regionText = string.IsNullOrWhiteSpace(RegionComboBox.Text)
            ? (selectedProfile?.Region ?? "us-west-2")
            : RegionComboBox.Text.Trim();

        return new AwsProfileConfig
        {
            AuthSource = _selectedAuthSource,
            ActiveProfileName = selectedProfile?.Name ?? ViewModel.Config.ActiveProfileName,
            Region = regionText,
            AccessKeyId = AccessKeyIdBox.Text.Trim(),
            SecretAccessKey = SecretKeyBox.Password,
            SessionToken = SessionTokenBox.Password,
            CustomServiceUrl = CustomEndpointBox.Text.Trim(),
            PreferDarkTheme = ViewModel.IsDarkTheme,
            AutoCheckUpdates = AutoCheckUpdatesCheckBox.IsChecked ?? true,
            IncludePrereleases = IncludePrereleasesCheckBox.IsChecked ?? false,
            GitHubUpdateToken = GitHubUpdateTokenBox.Password.Trim()
        };
    }

    private async void OnCheckUpdatesClick(object sender, RoutedEventArgs e)
    {
        var candidate = BuildCandidateConfig();
        await ViewModel.CheckForUpdatesAsync(silent: false, overrideConfig: candidate);
    }

    private async void OnInstallUpdateClick(object sender, RoutedEventArgs e)
    {
        await ViewModel.DownloadAndInstallUpdateAsync();
    }

    private async void OnTestCredentialsClick(object sender, RoutedEventArgs e)
    {
        var candidate = BuildCandidateConfig();
        var result = await ViewModel.TestCredentialsAsync(candidate);
        StatusGlyph.Glyph = result.IsSuccess ? "\uE73E" : "\uEA39";
        var brushKey = result.IsSuccess ? "DefrostSuccessBrush" : "DefrostErrorBrush";
        if (Application.Current.Resources.TryGetValue(brushKey, out var brush) && brush is Brush b)
        {
            StatusGlyph.Foreground = b;
        }
    }

    private async void OnSaveSettingsClick(object sender, RoutedEventArgs e)
    {
        var candidate = BuildCandidateConfig();
        await ViewModel.SaveSettingsAsync(candidate);
        StatusGlyph.Glyph = "\uE73E";
        ViewModel.CredentialStatusText = "Settings saved securely (DPAPI).";
    }
}
