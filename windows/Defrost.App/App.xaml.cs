using System.Reflection;
using System.Security;
using System.Text.RegularExpressions;
using Defrost.App.Services;
using Defrost.App.ViewModels;
using Defrost.App.Views;
using Defrost.Core.Services;
using Microsoft.UI.Xaml;
using Sentry;
using Sentry.Protocol;

namespace Defrost.App;

public partial class App : Application
{
    private static readonly Regex AwsAccessKeyRegex = new(@"\b(AKIA|ASIA)[0-9A-Z]{16}\b", RegexOptions.Compiled);

    public static MainViewModel ViewModel { get; private set; } = null!;
    public static Window? MainAppWindow { get; private set; }

    public App()
    {
        InitializeSentry();

        // Hook WinUI UnhandledException before InitializeComponent so startup XAML failures are captured
        UnhandledException += OnAppUnhandledException;

        InitializeComponent();
    }

    private static string? ResolveSentryDsn()
    {
        var envDsn = Environment.GetEnvironmentVariable("SENTRY_DSN");
        if (!string.IsNullOrWhiteSpace(envDsn))
        {
            return envDsn.Trim();
        }

        var metaDsn = Assembly.GetExecutingAssembly()
            .GetCustomAttributes<AssemblyMetadataAttribute>()
            .FirstOrDefault(a => string.Equals(a.Key, "SentryDsn", StringComparison.Ordinal))
            ?.Value;

        return string.IsNullOrWhiteSpace(metaDsn) ? null : metaDsn.Trim();
    }

    private static void InitializeSentry()
    {
        var dsn = ResolveSentryDsn();
        if (string.IsNullOrWhiteSpace(dsn))
        {
            return;
        }

        var version = Assembly.GetExecutingAssembly().GetName().Version?.ToString(3) ?? "0.1.0";

        SentrySdk.Init(options =>
        {
            options.Dsn = dsn;
            options.IsGlobalModeEnabled = true;
            options.AutoSessionTracking = true;
            options.SendDefaultPii = false;
            options.Release = $"defrost-windows@{version}";
#if DEBUG
            options.Environment = "development";
            options.TracesSampleRate = 1.0;
#else
            options.Environment = "production";
            options.TracesSampleRate = 0.2;
#endif
            // Use explicit UnhandledException handling so both JIT and trimmed/AOT builds capture crashes
            options.DisableWinUiUnhandledExceptionIntegration();

            // Scrub accidental AWS access key IDs from telemetry before sending
            options.SetBeforeSend(sentryEvent =>
            {
                if (sentryEvent.Message?.Formatted is string msg && AwsAccessKeyRegex.IsMatch(msg))
                {
                    sentryEvent.Message.Formatted = AwsAccessKeyRegex.Replace(msg, "[REDACTED_AWS_KEY]");
                }

                return sentryEvent;
            });
        });

        SentrySdk.ConfigureScope(scope =>
        {
            scope.SetTag("app.name", "Defrost");
            scope.SetTag("app.platform", "windows-winui3");
        });
    }

    [SecurityCritical]
    private static void OnAppUnhandledException(object sender, Microsoft.UI.Xaml.UnhandledExceptionEventArgs e)
    {
        // Capture reference first because WinUI clears e.Exception after access
        var exception = e.Exception;
        if (exception is not null)
        {
            exception.Data[Mechanism.HandledKey] = false;
            exception.Data[Mechanism.MechanismKey] = "Application.UnhandledException";
            SentrySdk.CaptureException(exception);
            SentrySdk.FlushAsync(TimeSpan.FromSeconds(2)).GetAwaiter().GetResult();
        }

        try
        {
            var logDir = Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                "Defrost");
            Directory.CreateDirectory(logDir);
            var entry = $"[{DateTimeOffset.UtcNow:O}] {e.Message}{Environment.NewLine}{exception}{Environment.NewLine}";
            File.AppendAllText(Path.Combine(logDir, "crash.log"), entry);
        }
        catch
        {
            // Ignore local log write failures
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
        var updateService = new AppUpdateService();

        ViewModel = new MainViewModel(profileDiscovery, vault, indexStore, s3Service, localFs, fuzzySearch, updateService);

        var window = new MainWindow(ViewModel);
        MainAppWindow = window;
        window.Activate();
    }
}
