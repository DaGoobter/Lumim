using Jellyfin.Plugin.HuefinDJ.Api;
using Jellyfin.Plugin.HuefinDJ.Hdr;
using Jellyfin.Plugin.HuefinDJ.Rewind;
using Jellyfin.Plugin.HuefinDJ.Tts;
using MediaBrowser.Controller;
using MediaBrowser.Controller.MediaEncoding;
using MediaBrowser.Controller.Plugins;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Logging;

namespace Jellyfin.Plugin.HuefinDJ;

public class PluginServiceRegistrator : IPluginServiceRegistrator
{
    public void RegisterServices(IServiceCollection serviceCollection, IServerApplicationHost applicationHost)
    {
        serviceCollection.AddSingleton<VoiceService>();
        serviceCollection.AddHostedService<StartupWarmup>();
        serviceCollection.AddSingleton<RewindService>();
        serviceCollection.AddHostedService<PlayRecorder>();
        serviceCollection.AddHostedService<SeerrAutoImport>();
        KeepHdr(serviceCollection);
    }

    /// <summary>Puts Huefin's HDR step in front of Jellyfin's own transcode manager (which still does all the work).</summary>
    private static void KeepHdr(IServiceCollection services)
    {
        var original = services.LastOrDefault(s => s.ServiceType == typeof(ITranscodeManager));
        if (original?.ImplementationType is not { } type)
        {
            return; // a future Jellyfin set up differently: leave it alone, and the playlist filter off with it
        }

        services.Remove(original);
        services.AddSingleton<ITranscodeManager>(sp => new HdrTranscodeManager(
            (ITranscodeManager)ActivatorUtilities.CreateInstance(sp, type),
            sp.GetRequiredService<ILogger<HdrTranscodeManager>>()));
        services.Configure<MvcOptions>(o => o.Filters.Add<HdrPlaylistFilter>());
    }
}
