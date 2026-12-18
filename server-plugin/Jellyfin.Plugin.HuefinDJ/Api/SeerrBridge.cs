using System.Collections.Concurrent;
using System.Net.Http.Headers;
using System.Text;
using System.Text.Json.Nodes;
using System.Xml.Linq;
using Microsoft.Extensions.Logging;

namespace Jellyfin.Plugin.HuefinDJ.Api;

/// <summary>
/// Talks to Seerr (Jellyseerr) with its API key, for the apps' Requests and for adding Jellyfin users to Seerr.
/// The address and key come from this plugin's settings, or, when those are empty, from the Jellyfin Enhanced
/// plugin's Seerr settings, so a server that already connected Seerr there needs nothing more.
/// </summary>
public static class SeerrBridge
{
    private static readonly HttpClient Http = new() { Timeout = TimeSpan.FromSeconds(20) };
    private static readonly ConcurrentDictionary<string, int> SeerrIds = new();
    private static readonly ConcurrentDictionary<string, int> SeerrNames = new(StringComparer.OrdinalIgnoreCase);
    private static readonly SemaphoreSlim ImportGate = new(1, 1);
    private static (DateTime At, string? Url, string? Key) borrowed;

    /// <summary>Where the key and address come from, for the settings page and logs.</summary>
    public static string Source => OwnKey is not null ? "Huefin DJ settings" : (Borrowed().Key is not null ? "Jellyfin Enhanced settings" : "not set");

    private static string? OwnKey => Plugin.Instance?.Configuration.SeerrApiKey?.Trim() is { Length: > 0 } k ? k : null;

    public static string? Key => OwnKey ?? Borrowed().Key;

    public static string BaseUrl
    {
        get
        {
            var a = Plugin.Instance?.Configuration.SeerrAddress?.Trim() ?? string.Empty;
            if (a.Length == 0 && OwnKey is null) { a = Borrowed().Url ?? string.Empty; }
            a = a.TrimEnd('/');
            if (a.Length == 0) { return "http://localhost:5055"; }
            if (!a.Contains("://", StringComparison.Ordinal)) { a = "http://" + a; }
            if (a.EndsWith("/api/v1", StringComparison.OrdinalIgnoreCase)) { a = a[..^7]; }
            return a;
        }
    }

    /// <summary>Jellyfin Enhanced's Seerr address and API key (re-read at most once a minute).</summary>
    private static (string? Url, string? Key) Borrowed()
    {
        var b = borrowed;
        if (DateTime.UtcNow - b.At < TimeSpan.FromMinutes(1)) { return (b.Url, b.Key); }
        string? url = null, key = null;
        try
        {
            var dir = Path.GetDirectoryName(Plugin.Instance?.ConfigurationFilePath ?? string.Empty);
            var file = dir is null ? null : Path.Combine(dir, "Jellyfin.Plugin.JellyfinEnhanced.xml");
            if (file is not null && File.Exists(file))
            {
                var root = XDocument.Load(file).Root;
                string? Read(string name) => root?.Elements().FirstOrDefault(e => e.Name.LocalName == name)?.Value?.Trim();
                if (Read("JellyseerrEnabled") is not "false")
                {
                    key = Read("JellyseerrApiKey") is { Length: > 0 } k ? k : null;
                    // Can hold several addresses (one per line or comma separated); the first is the one to use.
                    url = Read("JellyseerrUrls")?.Split(new[] { '\n', '\r', ',', ';' }, StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries)
                        .FirstOrDefault();
                }
            }
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException or System.Xml.XmlException)
        {
            // Unreadable: behave as if it isn't there.
        }

        borrowed = (DateTime.UtcNow, url, key);
        return (url, key);
    }

    public static async Task<(int Code, string Text)> Send(HttpMethod method, string path, string? body, int? asUser, ILogger log)
    {
        try
        {
            using var req = new HttpRequestMessage(method, BaseUrl + "/api/v1/" + path);
            req.Headers.Add("X-Api-Key", Key);
            if (asUser is int u) { req.Headers.Add("X-Api-User", u.ToString(System.Globalization.CultureInfo.InvariantCulture)); }
            req.Headers.Accept.Add(new MediaTypeWithQualityHeaderValue("application/json"));
            if (body is not null) { req.Content = new StringContent(body, Encoding.UTF8, "application/json"); }
            using var res = await Http.SendAsync(req).ConfigureAwait(false);
            return ((int)res.StatusCode, await res.Content.ReadAsStringAsync().ConfigureAwait(false));
        }
        catch (Exception e) when (e is HttpRequestException or TaskCanceledException or UriFormatException)
        {
            log.LogWarning("Huefin DJ: couldn't reach Seerr at {Url}: {Message}", BaseUrl, e.Message);
            return (0, string.Empty);
        }
    }

    private static string Norm(string jfId) => jfId.Replace("-", string.Empty, StringComparison.Ordinal).ToLowerInvariant();

    /// <summary>The Seerr user for this Jellyfin user, adding them from Jellyfin if Seerr doesn't have them yet.</summary>
    public static async Task<int?> SeerrUser(string jfId, string name, ILogger log)
    {
        jfId = Norm(jfId);
        int? Find() => SeerrIds.TryGetValue(jfId, out var a) ? a : (name.Length > 0 && SeerrNames.TryGetValue(name, out var b) ? (int?)b : null);
        if (Find() is int known) { return known; }
        await EnsureUsers(new[] { jfId }, log).ConfigureAwait(false);
        return Find();
    }

    /// <summary>Adds any of these Jellyfin users that Seerr doesn't know yet (one import call for all of them).</summary>
    public static async Task EnsureUsers(IEnumerable<string> jellyfinIds, ILogger log)
    {
        if (Key is null) { return; }
        await ImportGate.WaitAsync().ConfigureAwait(false);
        try
        {
            if (!await LoadUsers(log).ConfigureAwait(false)) { return; }
            var missing = jellyfinIds.Select(Norm).Where(id => id.Length > 0 && !SeerrIds.ContainsKey(id)).Distinct().ToList();
            if (missing.Count == 0) { return; }
            var payload = new JsonObject { ["jellyfinUserIds"] = new JsonArray(missing.Select(m => (JsonNode)m).ToArray()) }.ToJsonString();
            var (code, text) = await Send(HttpMethod.Post, "user/import-from-jellyfin", payload, null, log).ConfigureAwait(false);
            if (code is >= 200 and < 300) { log.LogInformation("Huefin DJ: added {Count} Jellyfin user(s) to Seerr", missing.Count); }
            else { log.LogWarning("Huefin DJ: Seerr didn't add {Users} ({Code}): {Text}", string.Join(",", missing), code, text); }
            await LoadUsers(log).ConfigureAwait(false);
        }
        finally { ImportGate.Release(); }
    }

    private static async Task<bool> LoadUsers(ILogger log)
    {
        var (code, text) = await Send(HttpMethod.Get, "user?take=1000&skip=0", null, null, log).ConfigureAwait(false);
        if (code != 200) { log.LogWarning("Huefin DJ: couldn't list Seerr users ({Code})", code); return false; }
        try
        {
            var results = JsonNode.Parse(text)?["results"]?.AsArray();
            if (results is null) { return false; }
            foreach (var u in results)
            {
                if (u?["id"] is not JsonValue idv || !idv.TryGetValue<int>(out var s)) { continue; }
                if (u["jellyfinUserId"] is JsonValue jv && jv.TryGetValue<string>(out var jf) && jf.Length > 0) { SeerrIds[Norm(jf)] = s; }
                if (u["jellyfinUsername"] is JsonValue nv && nv.TryGetValue<string>(out var jn) && jn.Length > 0) { SeerrNames[jn] = s; }
            }
            return true;
        }
        catch (System.Text.Json.JsonException) { return false; }
    }
}
