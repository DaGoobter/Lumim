using System.Text.RegularExpressions;

namespace Jellyfin.Plugin.HuefinDJ.Hdr;

/// <summary>
/// Turns the FFmpeg command Jellyfin wrote for an HDR movie (which converts the picture to standard color) into one
/// that keeps HDR: same speed limit, same size, 10-bit HEVC. Nothing else in the command changes.
/// </summary>
public static partial class HdrCommand
{
    /// <summary>The rewritten command, or null when it isn't one we know how to change safely.</summary>
    public static string? KeepHdr(string args, bool hlg)
    {
        var encoder = EncoderPattern().Match(args);
        if (!encoder.Success || args.Contains("-filter_complex", StringComparison.Ordinal))
        {
            return null; // not a HEVC encode, or subtitles are being drawn into the picture in standard color
        }

        var gpu = encoder.Groups[1].Value == "hevc_nvenc";
        var tonemap = gpu ? CudaTonemapPattern() : SoftwareTonemapPattern();
        if (tonemap.Count(args) != 1)
        {
            return null;
        }

        // The one step that throws HDR away. The GPU frames are already 10-bit; the software ones need saying so.
        var result = tonemap.Replace(args, gpu ? "null" : "format=yuv420p10le");

        // The picture must stay 10-bit, and the file must say it's HDR.
        result = ProfilePattern().Replace(result, string.Empty);
        result = LevelPattern().Replace(result, string.Empty);
        var color = " -profile:v:0 main10 -color_primaries:v:0 bt2020 -color_trc:v:0 "
            + (hlg ? "arib-std-b67" : "smpte2084") + " -colorspace:v:0 bt2020nc";
        result = EncoderPattern().Replace(result, m => m.Value + color, 1);
        if (!result.Contains("-tag:v:0 hvc1", StringComparison.Ordinal))
        {
            result = EncoderPattern().Replace(result, m => m.Value + " -tag:v:0 hvc1", 1);
        }

        return result;
    }

    [GeneratedRegex(@"-codec:v:0 (hevc_nvenc|libx265)(?= )")]
    private static partial Regex EncoderPattern();

    [GeneratedRegex(@"\btonemap_cuda=[^,""\[\]; ]+")]
    private static partial Regex CudaTonemapPattern();

    [GeneratedRegex(@"\btonemapx=[^,""\[\]; ]+")]
    private static partial Regex SoftwareTonemapPattern();

    [GeneratedRegex(@" -profile:v(:0)? \S+")]
    private static partial Regex ProfilePattern();

    [GeneratedRegex(@" -level(:v)?(:0)? \S+")]
    private static partial Regex LevelPattern();
}
