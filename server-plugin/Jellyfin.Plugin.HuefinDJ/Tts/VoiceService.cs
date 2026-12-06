using System.Diagnostics;
using System.Security.Cryptography;
using System.Text;
using MediaBrowser.Controller.MediaEncoding;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;

namespace Jellyfin.Plugin.HuefinDJ.Tts;

/// <summary>Turns DJ lines into audio: Kokoro for the voice, a disk cache for repeats, Jellyfin's ffmpeg for MP3.</summary>
public sealed class VoiceService : IDisposable
{
    private readonly ILogger<VoiceService> logger;
    private readonly IMediaEncoder mediaEncoder;
    private readonly Lazy<KokoroCore> core;

    public VoiceService(ILogger<VoiceService> logger, IMediaEncoder mediaEncoder)
    {
        this.logger = logger;
        this.mediaEncoder = mediaEncoder;
        core = new Lazy<KokoroCore>(() =>
        {
            var plugin = Plugin.Instance ?? throw new InvalidOperationException("Huefin DJ isn't loaded yet.");
            return new KokoroCore(plugin.InstallFolder, plugin.DataFolderPath, plugin.Configuration.Threads,
                message => logger.LogInformation("{Message}", message));
        });
    }

    public KokoroCore Core => core.Value;

    private string CacheFolder => Path.Combine(Plugin.Instance!.DataFolderPath, "cache");

    /// <summary>Start getting ready in the background (download and load the model).</summary>
    public void Warm()
    {
        _ = Task.Run(async () =>
        {
            try
            {
                await Core.EnsureReadyAsync().ConfigureAwait(false);
            }
            catch (Exception ex)
            {
                logger.LogWarning(ex, "Huefin DJ couldn't get the voice ready yet");
            }
        });
    }

    public async Task<(byte[] Data, string ContentType)> SpeakAsync(string text, string? voice, double? speed, string? format, CancellationToken cancellationToken)
    {
        var config = Plugin.Instance!.Configuration;
        voice = string.IsNullOrWhiteSpace(voice) || voice == "default" ? config.DefaultVoice : voice;
        var pace = (float)(speed is > 0 ? speed.Value : config.DefaultSpeed);
        var wantMp3 = !string.Equals(format, "wav", StringComparison.OrdinalIgnoreCase) && !string.Equals(format, "pcm", StringComparison.OrdinalIgnoreCase);

        var key = Hash($"{voice}|{pace:0.00}|{text}");
        Directory.CreateDirectory(CacheFolder);
        var mp3Path = Path.Combine(CacheFolder, key + ".mp3");
        var wavPath = Path.Combine(CacheFolder, key + ".wav");
        if (wantMp3 && File.Exists(mp3Path))
        {
            Touch(mp3Path);
            return (await File.ReadAllBytesAsync(mp3Path, cancellationToken).ConfigureAwait(false), "audio/mpeg");
        }

        if (File.Exists(wavPath))
        {
            Touch(wavPath);
            return (await File.ReadAllBytesAsync(wavPath, cancellationToken).ConfigureAwait(false), "audio/wav");
        }

        var started = Stopwatch.StartNew();
        var pcm = await Core.SpeakAsync(text, voice, pace, cancellationToken).ConfigureAwait(false);
        logger.LogDebug("Huefin DJ spoke {Seconds:0.0}s of audio in {Ms} ms", pcm.Length / 2.0 / KokoroCore.SampleRate, started.ElapsedMilliseconds);

        byte[] data;
        string type;
        var mp3 = wantMp3 ? await EncodeMp3Async(pcm, cancellationToken).ConfigureAwait(false) : null;
        if (mp3 != null)
        {
            data = mp3;
            type = "audio/mpeg";
            await File.WriteAllBytesAsync(mp3Path, data, cancellationToken).ConfigureAwait(false);
        }
        else
        {
            data = KokoroCore.ToWav(pcm);
            type = "audio/wav";
            await File.WriteAllBytesAsync(wavPath, data, cancellationToken).ConfigureAwait(false);
        }

        TrimCache(config.CacheSize);
        return (data, type);
    }

    /// <summary>Smaller files for phones away from home. Falls back to WAV if ffmpeg isn't available.</summary>
    private async Task<byte[]?> EncodeMp3Async(byte[] pcm, CancellationToken cancellationToken)
    {
        var ffmpeg = mediaEncoder.EncoderPath;
        if (string.IsNullOrEmpty(ffmpeg) || !File.Exists(ffmpeg))
        {
            return null;
        }

        try
        {
            var psi = new ProcessStartInfo(ffmpeg, $"-hide_banner -loglevel error -f s16le -ar {KokoroCore.SampleRate} -ac 1 -i pipe:0 -c:a libmp3lame -b:a 96k -f mp3 pipe:1")
            {
                RedirectStandardInput = true,
                RedirectStandardOutput = true,
                RedirectStandardError = true,
                UseShellExecute = false,
                CreateNoWindow = true,
            };
            using var process = Process.Start(psi);
            if (process == null)
            {
                return null;
            }

            using var output = new MemoryStream();
            var reading = process.StandardOutput.BaseStream.CopyToAsync(output, cancellationToken);
            var errors = process.StandardError.ReadToEndAsync(cancellationToken);
            await process.StandardInput.BaseStream.WriteAsync(pcm, cancellationToken).ConfigureAwait(false);
            process.StandardInput.Close();
            await reading.ConfigureAwait(false);
            await process.WaitForExitAsync(cancellationToken).ConfigureAwait(false);
            if (process.ExitCode != 0 || output.Length < 500)
            {
                logger.LogWarning("Huefin DJ couldn't make an MP3: {Error}", await errors.ConfigureAwait(false));
                return null;
            }

            return output.ToArray();
        }
        catch (Exception ex)
        {
            logger.LogWarning(ex, "Huefin DJ couldn't run ffmpeg");
            return null;
        }
    }

    private void TrimCache(int keep)
    {
        try
        {
            var files = new DirectoryInfo(CacheFolder).GetFiles().OrderByDescending(f => f.LastWriteTimeUtc).ToList();
            foreach (var f in files.Skip(Math.Max(20, keep)))
            {
                f.Delete();
            }
        }
        catch (IOException)
        {
        }
    }

    private static void Touch(string path)
    {
        try
        {
            File.SetLastWriteTimeUtc(path, DateTime.UtcNow);
        }
        catch (IOException)
        {
        }
    }

    private static string Hash(string s) => Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(s)))[..32].ToLowerInvariant();

    public void Dispose()
    {
        if (core.IsValueCreated)
        {
            core.Value.Dispose();
        }
    }
}

/// <summary>Gets the voice model ready when the server starts, so the first DJ line doesn't wait on a download.</summary>
public sealed class StartupWarmup : IHostedService
{
    private readonly VoiceService voice;

    public StartupWarmup(VoiceService voice) => this.voice = voice;

    public Task StartAsync(CancellationToken cancellationToken)
    {
        if (Plugin.Instance?.Configuration.DownloadOnStartup == true)
        {
            voice.Warm();
        }

        return Task.CompletedTask;
    }

    public Task StopAsync(CancellationToken cancellationToken) => Task.CompletedTask;
}
