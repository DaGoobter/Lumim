using MediaBrowser.Controller.Library;
using MediaBrowser.Controller.Session;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;

namespace Jellyfin.Plugin.HuefinDJ.Api;

/// <summary>
/// Makes sure every Jellyfin user is also a Seerr user, so nobody ever signs in to Seerr: everyone is added when the
/// server starts and every few hours after, and anyone new is added the moment they sign in to any app.
/// </summary>
public sealed class SeerrAutoImport : IHostedService, IDisposable
{
    private readonly ISessionManager sessions;
    private readonly IUserManager users;
    private readonly ILogger<SeerrAutoImport> log;
    private Timer? timer;

    public SeerrAutoImport(ISessionManager sessions, IUserManager users, ILogger<SeerrAutoImport> log)
    {
        this.sessions = sessions;
        this.users = users;
        this.log = log;
    }

    public Task StartAsync(CancellationToken cancellationToken)
    {
        sessions.SessionStarted += OnSession;
        // First sweep shortly after start-up (Seerr may still be starting too), then every 6 hours.
        timer = new Timer(_ => _ = SweepAsync(), null, TimeSpan.FromSeconds(45), TimeSpan.FromHours(6));
        return Task.CompletedTask;
    }

    public Task StopAsync(CancellationToken cancellationToken)
    {
        sessions.SessionStarted -= OnSession;
        timer?.Change(Timeout.Infinite, Timeout.Infinite);
        return Task.CompletedTask;
    }

    public void Dispose() => timer?.Dispose();

    private void OnSession(object? sender, SessionEventArgs e)
    {
        var id = e.SessionInfo?.UserId ?? Guid.Empty;
        if (id == Guid.Empty || SeerrBridge.Key is null) { return; }
        var name = e.SessionInfo?.UserName ?? string.Empty;
        _ = Task.Run(async () =>
        {
            try { await SeerrBridge.SeerrUser(id.ToString("N"), name, log).ConfigureAwait(false); }
            catch (Exception ex) { log.LogWarning(ex, "Huefin DJ: couldn't add {User} to Seerr", name); }
        });
    }

    /// <summary>Every Jellyfin user's id. Jellyfin 10.11 renamed this along the way, so ask for whichever exists.</summary>
    private IEnumerable<Guid> AllUserIds()
    {
        var t = users.GetType();
        if (t.GetMethod("GetUsersIds", Type.EmptyTypes)?.Invoke(users, null) is IEnumerable<Guid> a) { return a; }
        if (t.GetProperty("UsersIds")?.GetValue(users) is IEnumerable<Guid> b) { return b; }
        return Array.Empty<Guid>();
    }

    private async Task SweepAsync()
    {
        if (SeerrBridge.Key is null) { return; }
        try
        {
            var ids = AllUserIds().Select(u => u.ToString("N")).ToList();
            await SeerrBridge.EnsureUsers(ids, log).ConfigureAwait(false);
        }
        catch (Exception ex) { log.LogWarning(ex, "Huefin DJ: Seerr user sweep failed"); }
    }
}
