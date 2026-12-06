// Loads the packaged plugin folder the way Jellyfin does (from its own folder, not next to the app)
// and speaks a DJ line, to prove the native libraries, voices and model all work on this OS.
using System.Diagnostics;
using System.Reflection;

var pluginDir = Path.GetFullPath(args[0]);
var dataDir = Path.GetFullPath(args[1]);
var outFile = args.Length > 2 ? args[2] : "test.wav";
var asm = Assembly.LoadFrom(Path.Combine(pluginDir, "Jellyfin.Plugin.HuefinDJ.dll"));
var type = asm.GetType("Jellyfin.Plugin.HuefinDJ.Tts.KokoroCore", true)!;
var core = Activator.CreateInstance(type, pluginDir, dataDir, 0, (Action<string>)(m => Console.WriteLine("[core] " + m)))!;
var speak = type.GetMethod("SpeakAsync")!;
var toWav = type.GetMethod("ToWav")!;
foreach (var voice in new[] { "af_heart", "am_michael+am_puck", "af_heart(2)+af_bella" })
{
    var sw = Stopwatch.StartNew();
    var task = (Task<byte[]>)speak.Invoke(core, new object[] { "Up next, a little something from Fleetwood Mac. [pause:0.5s] This one's called Dreams.", voice, 1.1f, CancellationToken.None })!;
    var pcm = await task;
    var seconds = pcm.Length / 2.0 / 24000;
    Console.WriteLine($"{voice}: {seconds:0.00}s of audio in {sw.ElapsedMilliseconds} ms");
    if (seconds < 2) { Console.WriteLine("FAIL: too short"); return 1; }
    File.WriteAllBytes(voice.Replace('+', '-').Replace('(', '_').Replace(")", "") + ".wav", (byte[])toWav.Invoke(null, new object[] { pcm })!);
}
Console.WriteLine("PASS");
return 0;
