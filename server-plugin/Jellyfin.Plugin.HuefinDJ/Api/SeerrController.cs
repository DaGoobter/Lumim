using System.Collections.Concurrent;
using System.Net.Http.Headers;
using System.Net.Mime;
using System.Security.Claims;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Extensions.Logging;

namespace Jellyfin.Plugin.HuefinDJ.Api;

/// <summary>
/// Requests (Seerr / Jellyseerr) for everyone signed in to this Jellyfin server, with no second sign-in.
/// The apps call these endpoints with their normal Jellyfin sign-in; the plugin passes each call on to Seerr with
/// Seerr's API key, acting as the matching Seerr user (X-Api-User). Seerr still applies that person's own permissions,
/// so people only request and see what Seerr lets them, and only Seerr admins can approve.
/// People who aren't in Seerr yet are added from Jellyfin automatically. The API key never leaves the server.
/// </summary>
[ApiController]
[Route("HuefinDJ/Seerr")]
[Authorize]
[Produces(MediaTypeNames.Application.Json)]
public class SeerrController : ControllerBase
{
    private static readonly HttpClient Http = new() { Timeout = TimeSpan.FromSeconds(20) };
    private static readonly ConcurrentDictionary<string, int> SeerrIds = new();
    private static readonly ConcurrentDictionary<string, int> SeerrNames = new(StringComparer.OrdinalIgnoreCase);
    private static readonly SemaphoreSlim ImportGate = new(1, 1);
    private readonly ILogger<SeerrController> log;

    public SeerrController(ILogger<SeerrController> log) { this.log = log; }

    /// <summary>The only Seerr calls the apps need; everything else stays closed.</summary>
    private static readonly string[] Allowed = { "auth/me", "search", "discover/", "movie/", "tv/", "request" };

    private static string? Key => Plugin.Instance?.Configuration.SeerrApiKey?.Trim() is { Length: > 0 } k ? k : null;

    private static string BaseUrl
    {
        get
        {
            var a = Plugin.Instance?.Configuration.SeerrAddress?.Trim().TrimEnd('/') ?? string.Empty;
            if (a.Length == 0) { return "http://localhost:5055"; }
            if (!a.Contains("://", StringComparison.Ordinal)) { a = "http://" + a; }
            if (a.EndsWith("/api/v1", StringComparison.OrdinalIgnoreCase)) { a = a[..^7]; }
            return a;
        }
    }

    /// <summary>Whether requests are set up here. Apps check this first; when Enabled they skip any Seerr sign-in.</summary>
    [HttpGet("Status")]
    public async Task<ActionResult<object>> Status()
    {
        if (Key is null) { return new { Enabled = false, Reason = "No Seerr API key in the Huefin DJ plugin settings." }; }
        var (code, _) = await Send(HttpMethod.Get, "settings/main", null, null).ConfigureAwait(false);
        return code == 200 ? new { Enabled = true, Reason = (string?)null } : new { Enabled = false, Reason = (string?)$"Seerr answered {code}. Check the address and API key." };
    }

    /// <summary>Pass a call on to Seerr as the signed-in person (e.g. GET HuefinDJ/Seerr/api/request?take=40).</summary>
    [HttpGet("api/{**path}")]
    [HttpPost("api/{**path}")]
    public async Task<ActionResult> Proxy([FromRoute] string path)
    {
        if (Key is null) { return StatusCode(StatusCodes.Status503ServiceUnavailable, "Requests aren't set up on this server."); }
        path = (path ?? string.Empty).Trim('/');
        if (path.Contains("..", StringComparison.Ordinal) || !Allowed.Any(a => path == a.TrimEnd('/') || path.StartsWith(a, StringComparison.Ordinal)))
        {
            return NotFound();
        }

        var jfId = (User.FindFirstValue("Jellyfin-UserId") ?? string.Empty).Replace("-", string.Empty, StringComparison.Ordinal).ToLowerInvariant();
        if (jfId.Length == 0) { return Unauthorized(); }
        var name = User.FindFirstValue(ClaimTypes.Name) ?? User.Identity?.Name ?? string.Empty;
        var seerrId = await SeerrUser(jfId, name).ConfigureAwait(false);
        if (seerrId is null) { return StatusCode(StatusCodes.Status403Forbidden, "Couldn't add you to Seerr. Ask the server owner."); }

        string? body = null;
        if (HttpMethods.IsPost(Request.Method))
        {
            using var reader = new StreamReader(Request.Body, Encoding.UTF8);
            body = await reader.ReadToEndAsync().ConfigureAwait(false);
        }

        var method = HttpMethods.IsPost(Request.Method) ? HttpMethod.Post : HttpMethod.Get;
        var (code, text) = await Send(method, path + Request.QueryString.Value, body, seerrId).ConfigureAwait(false);
        if (code == 0) { return StatusCode(StatusCodes.Status502BadGateway, "Couldn't reach Seerr from the server."); }
        return new ContentResult { StatusCode = code, Content = text, ContentType = "application/json" };
    }

    /// <summary>The Seerr user for this Jellyfin user, adding them from Jellyfin if Seerr doesn't have them yet.</summary>
    private async Task<int?> SeerrUser(string jfId, string name)
    {
        int? Find() => SeerrIds.TryGetValue(jfId, out var a) ? a : (name.Length > 0 && SeerrNames.TryGetValue(name, out var b) ? (int?)b : null);
        if (Find() is int known) { return known; }
        await ImportGate.WaitAsync().ConfigureAwait(false);
        try
        {
            if (await LoadUsers().ConfigureAwait(false) && Find() is int found) { return found; }
            var payload = new JsonObject { ["jellyfinUserIds"] = new JsonArray(jfId) }.ToJsonString();
            var (code, text) = await Send(HttpMethod.Post, "user/import-from-jellyfin", payload, null).ConfigureAwait(false);
            log.LogInformation("Huefin DJ: added Jellyfin user {User} to Seerr ({Code})", jfId, code);
            if (code is < 200 or >= 300) { log.LogWarning("Huefin DJ: Seerr import failed: {Text}", text); }
            return await LoadUsers().ConfigureAwait(false) ? Find() : null;
        }
        finally { ImportGate.Release(); }
    }

    private async Task<bool> LoadUsers()
    {
        var (code, text) = await Send(HttpMethod.Get, "user?take=1000&skip=0", null, null).ConfigureAwait(false);
        if (code != 200) { log.LogWarning("Huefin DJ: couldn't list Seerr users ({Code})", code); return false; }
        try
        {
            var results = JsonNode.Parse(text)?["results"]?.AsArray();
            if (results is null) { return false; }
            foreach (var u in results)
            {
                if (u?["id"] is not JsonValue idv || !idv.TryGetValue<int>(out var s)) { continue; }
                if (u["jellyfinUserId"] is JsonValue jv && jv.TryGetValue<string>(out var jf) && jf.Length > 0)
                {
                    SeerrIds[jf.Replace("-", string.Empty, StringComparison.Ordinal).ToLowerInvariant()] = s;
                }
                if (u["jellyfinUsername"] is JsonValue nv && nv.TryGetValue<string>(out var jn) && jn.Length > 0) { SeerrNames[jn] = s; }
            }
            return true;
        }
        catch (JsonException) { return false; }
    }

    private async Task<(int Code, string Text)> Send(HttpMethod method, string path, string? body, int? asUser)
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
}
