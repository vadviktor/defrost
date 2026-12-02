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
