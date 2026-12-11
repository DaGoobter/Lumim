using Jellyfin.Plugin.HuefinDJ.Configuration;
using MediaBrowser.Common.Configuration;
using MediaBrowser.Common.Plugins;
using MediaBrowser.Model.Plugins;
using MediaBrowser.Model.Serialization;

namespace Jellyfin.Plugin.HuefinDJ;

/// <summary>
/// Huefin DJ: gives every Huefin app on this server a natural DJ voice (Kokoro), generated right here on the server.
/// </summary>
public class Plugin : BasePlugin<PluginConfiguration>, IHasWebPages
{
    public Plugin(IApplicationPaths applicationPaths, IXmlSerializer xmlSerializer)
        : base(applicationPaths, xmlSerializer)
    {
        Instance = this;
        JellyfinDataPath = applicationPaths.DataPath;
    }

    /// <summary>Jellyfin's own data folder (where the Playback Reporting plugin keeps playback_reporting.db).</summary>
    public static string JellyfinDataPath { get; private set; } = string.Empty;

    public static Plugin? Instance { get; private set; }

    public override string Name => "Huefin DJ";

    public override Guid Id => Guid.Parse("31488551-796e-4d67-b595-7aa340e112a7");

    public override string Description => "A natural-sounding DJ voice for Huefin's music stations, generated on your server.";

    /// <summary>The folder the plugin's files were installed into (native libraries and voices live here).</summary>
    public string InstallFolder => Path.GetDirectoryName(AssemblyFilePath) ?? AppContext.BaseDirectory;

    public IEnumerable<PluginPageInfo> GetPages()
    {
        return new[]
        {
            new PluginPageInfo
            {
                Name = Name,
                EmbeddedResourcePath = GetType().Namespace + ".Configuration.configPage.html",
            },
        };
    }
}
