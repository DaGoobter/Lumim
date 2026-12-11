using System.Reflection;
using System.Runtime.InteropServices;
using System.Text.RegularExpressions;
using KokoroSharp;
using KokoroSharp.Core;
using KokoroSharp.Processing;
using Microsoft.ML.OnnxRuntime;

namespace Jellyfin.Plugin.HuefinDJ.Tts;

/// <summary>
/// The Kokoro voice itself, with no Jellyfin dependencies (so it can be tested on its own).
/// Output is 24 kHz, 16-bit mono PCM.
/// </summary>
public sealed class KokoroCore : IDisposable
{
    public const int SampleRate = 24000;
    public const string ModelUrl = "https://github.com/Lyrcaxis/KokoroSharpBinaries/releases/download/v2.0.0/kokoro.onnx";

    private static readonly Regex PauseTag = new(@"\s*\[pause:(\d+(?:\.\d+)?)s\]\s*", RegexOptions.IgnoreCase | RegexOptions.Compiled);
    private static readonly Regex MixPart = new(@"^\s*([a-z]{2}_[a-z0-9_]+)\s*(?:\(\s*(\d+(?:\.\d+)?)\s*\))?\s*$", RegexOptions.IgnoreCase | RegexOptions.Compiled);
    private static int resolverInstalled;
    private static string? nativeFolder;

    private readonly string installFolder;
    private readonly string dataFolder;
    private readonly int threads;
    private readonly Action<string> log;
    private readonly SemaphoreSlim loadLock = new(1, 1);
    private readonly SemaphoreSlim speakLock = new(1, 1);
    private readonly Dictionary<string, KokoroVoice> mixes = new(StringComparer.OrdinalIgnoreCase);
    private KokoroWavSynthesizer? synth;

    public KokoroCore(string installFolder, string dataFolder, int threads, Action<string>? log = null)
    {
        this.installFolder = installFolder;
        this.dataFolder = dataFolder;
        // Half the computer's threads, up to 12 (a 32-thread PC makes a line about twice as fast as with the old cap of 4).
        this.threads = threads > 0 ? threads : Math.Clamp(Environment.ProcessorCount / 2, 1, 12);
        this.log = log ?? (_ => { });
        Directory.CreateDirectory(dataFolder);
        InstallNativeResolver(installFolder);
    }

    /// <summary>not-downloaded, downloading, loading, ready or error.</summary>
    public string State { get; private set; } = "not-downloaded";

    public double Progress { get; private set; }

    public string? Error { get; private set; }

    public string ModelPath => Path.Combine(dataFolder, "kokoro.onnx");

    public IReadOnlyList<string> Voices =>
        KokoroVoiceManager.Voices.Select(v => v.Name).Where(n => n.Length > 2 && n[2] == '_').OrderBy(n => n).ToList();

    public bool IsReady => synth != null;

    /// <summary>Download the model if needed and load it. Safe to call many times.</summary>
    public async Task EnsureReadyAsync(CancellationToken cancellationToken = default)
    {
        if (synth != null)
        {
            return;
        }

        await loadLock.WaitAsync(cancellationToken).ConfigureAwait(false);
        try
        {
            if (synth != null)
            {
                return;
            }

            Error = null;
            if (!File.Exists(ModelPath) || new FileInfo(ModelPath).Length < 50_000_000)
            {
                State = "downloading";
                await DownloadModelAsync(cancellationToken).ConfigureAwait(false);
            }

            State = "loading";
            log($"Loading the Kokoro voice model ({threads} threads)");
            var voicesFolder = Path.Combine(installFolder, "voices");
            if (KokoroVoiceManager.Voices.Count == 0)
            {
                KokoroVoiceManager.LoadVoicesFromPath(voicesFolder);
            }

            var options = new SessionOptions { IntraOpNumThreads = threads, InterOpNumThreads = 1 };
            synth = new KokoroWavSynthesizer(ModelPath, options);
            State = "ready";
            Progress = 1;
            log($"Kokoro is ready with {KokoroVoiceManager.Voices.Count} voices");
        }
        catch (Exception ex)
        {
            State = "error";
            Error = ex.Message;
            log("Kokoro failed to start: " + ex);
            throw;
        }
        finally
        {
            loadLock.Release();
        }
    }

    private async Task DownloadModelAsync(CancellationToken cancellationToken)
    {
        log("Downloading the Kokoro voice model (about 320 MB, once)");
        using var http = new HttpClient { Timeout = TimeSpan.FromMinutes(30) };
        http.DefaultRequestHeaders.UserAgent.ParseAdd("HuefinDJ/1.0");
        using var response = await http.GetAsync(ModelUrl, HttpCompletionOption.ResponseHeadersRead, cancellationToken).ConfigureAwait(false);
        response.EnsureSuccessStatusCode();
        var total = response.Content.Headers.ContentLength ?? 330_000_000;
        var tmp = ModelPath + ".download";
        await using (var source = await response.Content.ReadAsStreamAsync(cancellationToken).ConfigureAwait(false))
        await using (var file = new FileStream(tmp, FileMode.Create, FileAccess.Write, FileShare.None, 1 << 16, true))
        {
            var buffer = new byte[1 << 16];
            long read = 0;
            int n;
            while ((n = await source.ReadAsync(buffer, cancellationToken).ConfigureAwait(false)) > 0)
            {
                await file.WriteAsync(buffer.AsMemory(0, n), cancellationToken).ConfigureAwait(false);
                read += n;
                Progress = Math.Min(0.99, (double)read / total);
            }
        }

        File.Move(tmp, ModelPath, true);
        log("Kokoro voice model downloaded");
    }

    /// <summary>
    /// Speak a line. Understands "[pause:0.5s]" markers and voice mixes like "af_heart(2)+af_bella".
    /// Returns 16-bit PCM at 24 kHz, mono.
    /// </summary>
    public async Task<byte[]> SpeakAsync(string text, string voiceSpec, float speed, CancellationToken cancellationToken = default)
    {
        await EnsureReadyAsync(cancellationToken).ConfigureAwait(false);
        var voice = ResolveVoice(voiceSpec);
        speed = Math.Clamp(speed, 0.5f, 2f);

        await speakLock.WaitAsync(cancellationToken).ConfigureAwait(false);
        try
        {
            using var output = new MemoryStream();
            var config = new KokoroTTSPipelineConfig(new DefaultSegmentationConfig { MaxFirstSegmentLength = 510 })
            {
                Speed = speed,
                // Radio pacing: short breaths between sentences.
                SecondsOfPauseBetweenProperSegments = new PauseAfterSegmentStrategy(0.08f, 0.3f, 0.3f, 0.3f, 0.3f, 0.3f),
            };

            var last = 0;
            foreach (Match m in PauseTag.Matches(text))
            {
                await AppendSpeech(output, text[last..m.Index], voice, config).ConfigureAwait(false);
                AppendSilence(output, double.Parse(m.Groups[1].Value, System.Globalization.CultureInfo.InvariantCulture));
                last = m.Index + m.Length;
            }

            await AppendSpeech(output, text[last..], voice, config).ConfigureAwait(false);
            AppendSilence(output, 0.12);
            return output.ToArray();
        }
        finally
        {
            speakLock.Release();
        }
    }

    private async Task AppendSpeech(MemoryStream output, string piece, KokoroVoice voice, KokoroTTSPipelineConfig config)
    {
        piece = piece.Trim();
        if (piece.Length == 0 || !piece.Any(char.IsLetterOrDigit))
        {
            return;
        }

        var pcm = await synth!.SynthesizeAsync(piece, voice, config).ConfigureAwait(false);
        output.Write(pcm, 0, pcm.Length);
    }

    private static void AppendSilence(MemoryStream output, double seconds)
    {
        var samples = (int)(Math.Clamp(seconds, 0, 5) * SampleRate);
        output.Write(new byte[samples * 2], 0, samples * 2);
    }

    /// <summary>"af_heart", "af_heart+af_bella" or "af_heart(2)+af_bella(1)". Unknown names fall back to af_heart.</summary>
    public KokoroVoice ResolveVoice(string? spec)
    {
        spec = string.IsNullOrWhiteSpace(spec) ? "af_heart" : spec.Trim();
        lock (mixes)
        {
            if (mixes.TryGetValue(spec, out var cached))
            {
                return cached;
            }

            var parts = new List<(KokoroVoice Voice, float Weight)>();
            foreach (var raw in spec.Split('+'))
            {
                var m = MixPart.Match(raw);
                if (!m.Success)
                {
                    continue;
                }

                var found = KokoroVoiceManager.Voices.FirstOrDefault(v => v.Name.Equals(m.Groups[1].Value, StringComparison.OrdinalIgnoreCase));
                if (found == null)
                {
                    continue;
                }

                var weight = m.Groups[2].Success ? float.Parse(m.Groups[2].Value, System.Globalization.CultureInfo.InvariantCulture) : 1f;
                parts.Add((found, weight));
            }

            KokoroVoice voice = parts.Count switch
            {
                0 => KokoroVoiceManager.Voices.First(v => v.Name.Equals("af_heart", StringComparison.OrdinalIgnoreCase)),
                1 => parts[0].Voice,
                _ => KokoroVoiceManager.Mix(parts.ToArray()),
            };
            mixes[spec] = voice;
            return voice;
        }
    }

    /// <summary>A WAV file around raw 16-bit mono PCM.</summary>
    public static byte[] ToWav(byte[] pcm)
    {
        using var ms = new MemoryStream(44 + pcm.Length);
        using var w = new BinaryWriter(ms);
        w.Write("RIFF"u8);
        w.Write(36 + pcm.Length);
        w.Write("WAVE"u8);
        w.Write("fmt "u8);
        w.Write(16);
        w.Write((short)1);
        w.Write((short)1);
        w.Write(SampleRate);
        w.Write(SampleRate * 2);
        w.Write((short)2);
        w.Write((short)16);
        w.Write("data"u8);
        w.Write(pcm.Length);
        w.Write(pcm);
        w.Flush();
        return ms.ToArray();
    }

    /// <summary>
    /// The plugin's native ONNX Runtime library lives in the plugin folder, not next to Jellyfin, so point .NET at it.
    /// </summary>
    private static void InstallNativeResolver(string installFolder)
    {
        nativeFolder = Path.Combine(installFolder, "runtimes", RuntimeId(), "native");
        if (Interlocked.Exchange(ref resolverInstalled, 1) == 1)
        {
            return;
        }

        // On Windows the library ships as "onnxruntime.dll.native" because Jellyfin tries to load every .dll as .NET code.
        var file = OperatingSystem.IsWindows() ? "onnxruntime.dll.native" : OperatingSystem.IsMacOS() ? "libonnxruntime.dylib" : "libonnxruntime.so";
        var full = Path.Combine(nativeFolder, file);
        if (!File.Exists(full) && OperatingSystem.IsWindows())
        {
            full = Path.Combine(nativeFolder, "onnxruntime.dll");
        }
        IntPtr handle = IntPtr.Zero;
        if (File.Exists(full))
        {
            NativeLibrary.TryLoad(full, out handle);
        }

        try
        {
            NativeLibrary.SetDllImportResolver(typeof(SessionOptions).Assembly, (name, assembly, path) =>
            {
                if (!name.Contains("onnxruntime", StringComparison.OrdinalIgnoreCase))
                {
                    return IntPtr.Zero;
                }

                if (handle != IntPtr.Zero && !name.Contains("providers", StringComparison.OrdinalIgnoreCase))
                {
                    return handle;
                }

                var candidate = Path.Combine(nativeFolder!, name.EndsWith(".dll", StringComparison.OrdinalIgnoreCase) || name.Contains(".so") || name.EndsWith(".dylib", StringComparison.Ordinal)
                    ? name
                    : OperatingSystem.IsWindows() ? name + ".dll" : OperatingSystem.IsMacOS() ? "lib" + name + ".dylib" : "lib" + name + ".so");
                return NativeLibrary.TryLoad(candidate, out var h) ? h : IntPtr.Zero;
            });
        }
        catch (InvalidOperationException)
        {
            // ONNX Runtime already installed its own resolver; the library we loaded above is used by name.
        }
    }

    private static string RuntimeId()
    {
        var arch = RuntimeInformation.ProcessArchitecture switch
        {
            Architecture.Arm64 => "arm64",
            Architecture.Arm => "arm",
            Architecture.X86 => "x86",
            _ => "x64",
        };
        var os = OperatingSystem.IsWindows() ? "win" : OperatingSystem.IsMacOS() ? "osx" : "linux";
        return os + "-" + arch;
    }

    public void Dispose()
    {
        synth?.Dispose();
        loadLock.Dispose();
        speakLock.Dispose();
    }
}
