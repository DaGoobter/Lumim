using System.Text;
using System.Text.RegularExpressions;
using Jellyfin.Data.Enums;
using MediaBrowser.Common.Configuration;
using MediaBrowser.Controller.Configuration;
using MediaBrowser.Controller.Library;
using MediaBrowser.Controller.MediaEncoding;
using MediaBrowser.Model.Entities;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.Filters;
using Microsoft.AspNetCore.WebUtilities;
using Microsoft.Extensions.Logging;

namespace Jellyfin.Plugin.HuefinDJ.Hdr;

/// <summary>
/// When a Huefin app adds huefinHdr=1 to its stream address, and Jellyfin was about to convert an HDR movie to standard
/// color, this offers the app an HDR HEVC version instead. Any other request, and any other app, is left alone.
/// </summary>
public sealed partial class HdrPlaylistFilter : IAsyncResultFilter
{
    /// <summary>What the app sends: "my screen shows HDR".</summary>
    public const string AskFlag = "huefinHdr";

    /// <summary>What this filter adds to the streams it changed, for <see cref="HdrTranscodeManager"/>.</summary>
    public const string KeepFlag = "huefinKeepHdr";

    private readonly IMediaSourceManager mediaSources;
    private readonly IServerConfigurationManager configuration;
    private readonly ILogger<HdrPlaylistFilter> logger;

    public HdrPlaylistFilter(IMediaSourceManager mediaSources, IServerConfigurationManager configuration, ILogger<HdrPlaylistFilter> logger)
    {
        this.mediaSources = mediaSources;
        this.configuration = configuration;
        this.logger = logger;
    }

    public static bool IsHlg(MediaStream? video)
        => video?.VideoRangeType is VideoRangeType.HLG or VideoRangeType.DOVIWithHLG;

    /// <summary>
    /// HDR with a normal HDR10 or HLG picture in it. Dolby Vision Profile 5 has none (its colors would come out purple
    /// and green), so it keeps going through Jellyfin's own conversion.
    /// </summary>
    public static bool CanKeep(MediaStream? video)
        => video?.VideoRangeType is VideoRangeType.HDR10 or VideoRangeType.HDR10Plus or VideoRangeType.HLG
            or VideoRangeType.DOVIWithHDR10 or VideoRangeType.DOVIWithHDR10Plus or VideoRangeType.DOVIWithHLG
            or VideoRangeType.DOVIWithEL or VideoRangeType.DOVIWithELHDR10Plus;

    public async Task OnResultExecutionAsync(ResultExecutingContext context, ResultExecutionDelegate next)
    {
        var request = context.HttpContext.Request;
        if (context.Result is FileContentResult file
            && request.Query[AskFlag] == "1"
            && request.Path.Value?.EndsWith("/master.m3u8", StringComparison.OrdinalIgnoreCase) == true)
        {
            try
            {
                if (ServerCanEncode() && FindVideo(context) is { } video && CanKeep(video))
                {
                    var text = Encoding.UTF8.GetString(file.FileContents);
                    file.FileContents = Encoding.UTF8.GetBytes(Rewrite(text, IsHlg(video)));
                }
            }
            catch (Exception ex)
            {
                logger.LogWarning(ex, "Huefin HDR: leaving this stream as Jellyfin made it");
            }
        }

        await next().ConfigureAwait(false);
    }

    /// <summary>
    /// Changes the streams Jellyfin would convert to standard color into HDR HEVC ones. If the movie's picture is being
    /// sent untouched (a stream already marked as HDR), nothing needs changing.
    /// </summary>
    public static string Rewrite(string playlist, bool hlg)
    {
        var lines = playlist.Split('\n');
        if (lines.Any(l => l.StartsWith("#EXT-X-STREAM-INF:", StringComparison.Ordinal)
            && (l.Contains("VIDEO-RANGE=PQ", StringComparison.Ordinal) || l.Contains("VIDEO-RANGE=HLG", StringComparison.Ordinal))))
        {
            return playlist;
        }

        for (var i = 0; i + 1 < lines.Length; i++)
        {
            var info = lines[i];
            if (!info.StartsWith("#EXT-X-STREAM-INF:", StringComparison.Ordinal) || !info.Contains("VIDEO-RANGE=SDR", StringComparison.Ordinal))
            {
                continue;
            }

            var address = lines[i + 1].TrimEnd('\r');
            var split = address.IndexOf('?', StringComparison.Ordinal);
            if (split < 0)
            {
                continue;
            }

            var query = QueryHelpers.ParseQuery(address[split..]);
            // Subtitles drawn into the picture are drawn in standard color.
            if (query.Any(q => q.Key.Equals("SubtitleMethod", StringComparison.OrdinalIgnoreCase) && q.Value == "Encode")
                && query.Any(q => q.Key.Equals("SubtitleStreamIndex", StringComparison.OrdinalIgnoreCase)
                    && int.TryParse(q.Value, out var index) && index >= 0))
            {
                continue;
            }

            foreach (var key in query.Keys.Where(k => k.Equals("VideoCodec", StringComparison.OrdinalIgnoreCase)
                         || k.Equals("AllowVideoStreamCopy", StringComparison.OrdinalIgnoreCase)
                         || k.Equals(AskFlag, StringComparison.Ordinal)).ToList())
            {
                query.Remove(key);
            }

            query["VideoCodec"] = "hevc";
            query["AllowVideoStreamCopy"] = "false";
            query[KeepFlag] = "1";
            lines[i + 1] = QueryHelpers.AddQueryString(address[..split], query);
            info = info.Replace("VIDEO-RANGE=SDR", hlg ? "VIDEO-RANGE=HLG" : "VIDEO-RANGE=PQ", StringComparison.Ordinal);
            // HEVC Main 10, up to 4K at 60 frames.
            lines[i] = VideoCodecPattern().Replace(info, "hvc1.2.4.L153.B0");
        }

        return string.Join('\n', lines);
    }

    /// <summary>Nvidia encoding with HDR conversion on: the setup whose command we know how to change.</summary>
    private bool ServerCanEncode()
    {
        if (Plugin.Instance?.Configuration.KeepHdr != true)
        {
            return false;
        }

        var options = configuration.GetEncodingOptions();
        if (!options.AllowHevcEncoding || !options.EnableHardwareEncoding)
        {
            return false;
        }

        return options.HardwareAccelerationType == HardwareAccelerationType.nvenc
            ? options.EnableTonemapping
            : options.HardwareAccelerationType == HardwareAccelerationType.none && Plugin.Instance.Configuration.KeepHdrWithoutGpu;
    }

    private MediaStream? FindVideo(ResultExecutingContext context)
    {
        if (!Guid.TryParse(context.RouteData.Values["itemId"]?.ToString(), out var itemId))
        {
            return null;
        }

        // Another version of the same movie has its own id.
        if (Guid.TryParse(context.HttpContext.Request.Query["MediaSourceId"], out var sourceId))
        {
            itemId = sourceId;
        }

        return mediaSources.GetMediaStreams(itemId).FirstOrDefault(s => s.Type == MediaStreamType.Video);
    }

    [GeneratedRegex(@"(avc1|avc3|hvc1|hev1)\.[A-Za-z0-9.]+")]
    private static partial Regex VideoCodecPattern();
}
