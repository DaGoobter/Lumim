using System.Collections.Concurrent;
using System.Text.Json;
using MediaBrowser.Controller.Library;
using MediaBrowser.Controller.Session;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;

namespace Jellyfin.Plugin.HuefinDJ.Rewind;

/// <summary>
/// Keeps Huefin's own play-by-play log (rewind-plays.jsonl) so Rewind has full history on servers without the
/// Playback Reporting plugin. One small line per finished play.
/// </summary>
public sealed class PlayRecorder : IHostedService
{
    private readonly ISessionManager sessions;
    private readonly ILogger<PlayRecorder> log;
    private readonly ConcurrentDictionary<string, DateTime> started = new();
    private static readonly object FileLock = new();

    public PlayRecorder(ISessionManager sessions, ILogger<PlayRecorder> log)
    {
        this.sessions = sessions;
        this.log = log;
    }

    public Task StartAsync(CancellationToken cancellationToken)
    {
        sessions.PlaybackStart += OnStart;
        sessions.PlaybackStopped += OnStop;
        return Task.CompletedTask;
    }

    public Task StopAsync(CancellationToken cancellationToken)
    {
        sessions.PlaybackStart -= OnStart;
        sessions.PlaybackStopped -= OnStop;
        return Task.CompletedTask;
    }

    private static string Key(PlaybackProgressEventArgs e) => (e.PlaySessionId ?? e.DeviceId ?? string.Empty) + "|" + (e.Item?.Id.ToString("N") ?? string.Empty);

    private void OnStart(object? sender, PlaybackProgressEventArgs e) => started[Key(e)] = DateTime.Now;

    private void OnStop(object? sender, PlaybackStopEventArgs e)
    {
        try
        {
            if (e.Item == null || e.Users == null || e.Users.Count == 0) { return; }
            var now = DateTime.Now;
            var begin = started.TryRemove(Key(e), out var b) ? b : now;
            var secs = (int)(now - begin).TotalSeconds;
            if (e.Item.RunTimeTicks is long t && t > 0) { secs = Math.Min(secs, (int)(t / 10_000_000) + 900); }
            if (secs < 30) { return; }
            var type = e.Item.GetType().Name;
            var lines = e.Users.Select(u => JsonSerializer.Serialize(new Play(begin, u.Id, e.Item.Id, type, e.Item.Name ?? string.Empty, e.ClientName ?? string.Empty, e.DeviceName ?? string.Empty, secs)));
            lock (FileLock)
            {
                Directory.CreateDirectory(Path.GetDirectoryName(RewindService.OwnLogPath)!);
                System.IO.File.AppendAllLines(RewindService.OwnLogPath, lines);
            }
        }
        catch (Exception ex) { log.LogDebug(ex, "Rewind: couldn't log a play"); }
    }
}
