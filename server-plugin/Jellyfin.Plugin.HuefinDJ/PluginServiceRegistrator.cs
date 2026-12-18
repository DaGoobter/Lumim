using Jellyfin.Plugin.HuefinDJ.Api;
using Jellyfin.Plugin.HuefinDJ.Rewind;
using Jellyfin.Plugin.HuefinDJ.Tts;
using MediaBrowser.Controller;
using MediaBrowser.Controller.Plugins;
using Microsoft.Extensions.DependencyInjection;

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
    }
}
