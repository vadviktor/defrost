using Microsoft.UI.Dispatching;
using Microsoft.UI.Xaml;
using Velopack;

namespace Defrost.App;

public static class Program
{
    [STAThread]
    private static void Main(string[] args)
    {
        // Velopack must run first before WinUI initializes so install/update/uninstall
        // lifecycle hooks execute cleanly and exit without launching the UI.
        VelopackApp.Build().Run();

        WinRT.ComWrappersSupport.InitializeComWrappers();
        Application.Start(p =>
        {
            var context = new DispatcherQueueSynchronizationContext(DispatcherQueue.GetForCurrentThread());
            SynchronizationContext.SetSynchronizationContext(context);
            _ = new App();
        });
    }
}
