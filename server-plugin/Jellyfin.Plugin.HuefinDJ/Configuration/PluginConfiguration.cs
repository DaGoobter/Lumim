using MediaBrowser.Model.Plugins;

namespace Jellyfin.Plugin.HuefinDJ.Configuration;

public class PluginConfiguration : BasePluginConfiguration
{
    /// <summary>The voice used when an app doesn't ask for one. Mixes look like "af_heart(2)+af_bella".</summary>
    public string DefaultVoice { get; set; } = "af_heart";

    /// <summary>Talking pace when an app doesn't ask for one. Radio hosts talk a touch quicker than narrators.</summary>
    public double DefaultSpeed { get; set; } = 1.1;

    /// <summary>Download the voice model as soon as the server starts, instead of on the first DJ line.</summary>
    public bool DownloadOnStartup { get; set; } = true;

    /// <summary>How many generated lines to keep on disk, so repeated intros come back instantly.</summary>
    public int CacheSize { get; set; } = 300;

    /// <summary>CPU threads for the voice. 0 picks automatically (half the cores, at most 4).</summary>
    public int Threads { get; set; }

    /// <summary>Seerr (Jellyseerr) address as this server reaches it. Empty tries http://localhost:5055.</summary>
    public string SeerrAddress { get; set; } = string.Empty;

    /// <summary>Seerr's API key (Seerr → Settings → General). Stays on the server; the apps never see it.</summary>
    public string SeerrApiKey { get; set; } = string.Empty;

    /// <summary>The address that works away from home (https://…). Apps signed in at home learn it from here.</summary>
    public string OutsideAddress { get; set; } = string.Empty;

    /// <summary>Keep HDR when a movie is sent as a lighter stream to a Huefin app with an HDR screen (Nvidia cards).</summary>
    public bool KeepHdr { get; set; } = true;

    /// <summary>Also without a graphics card. Off: HEVC on the processor alone is too slow for most servers.</summary>
    public bool KeepHdrWithoutGpu { get; set; }
}
