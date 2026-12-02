using Defrost.App.ViewModels;
using Defrost.App.Views;
using Defrost.Core.Services;
using Microsoft.UI.Xaml;

namespace Defrost.App;

public partial class App : Application
{
    public static MainViewModel ViewModel { get; private set; } = null!;
    public static Window? MainAppWindow { get; private set; }

    public App()
    {
        InitializeComponent();
        UnhandledException += OnAppUnhandledException;
    }

    private static void OnAppUnhandledException(object sender, Microsoft.UI.Xaml.UnhandledExceptionEventArgs e)
    {
        try
        {
            var logDir = Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                "Defrost");
            Directory.CreateDirectory(logDir);
            var entry = $"[{DateTimeOffset.UtcNow:O}] {e.Message}{Environment.NewLine}{e.Exception}{Environment.NewLine}";
            File.AppendAllText(Path.Combine(logDir, "crash.log"), entry);
        }
        catch
        {
            // Ignore logging failures
        }
    }

    protected override void OnLaunched(LaunchActivatedEventArgs args)
    {
        var profileDiscovery = new AwsProfileDiscoveryService();
        var vault = new DpapiCredentialVaultService();
        var indexStore = new LocalIndexStoreService();
        var s3Service = new AwsS3ClientService();
        var localFs = new LocalFileSystemService();
        var fuzzySearch = new FuzzySearchEngine();

        ViewModel = new MainViewModel(profileDiscovery, vault, indexStore, s3Service, localFs, fuzzySearch);

        var window = new MainWindow(ViewModel);
        MainAppWindow = window;
        window.Activate();
    }
}
