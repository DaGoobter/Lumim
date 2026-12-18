using System.Net.Mime;
using System.Security.Claims;
using System.Text;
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
    private readonly ILogger<SeerrController> log;

    public SeerrController(ILogger<SeerrController> log) { this.log = log; }

    /// <summary>The only Seerr calls the apps need; everything else stays closed.</summary>
    private static readonly string[] Allowed = { "auth/me", "search", "discover/", "movie/", "tv/", "request" };

    private static string? Key => SeerrBridge.Key;

    /// <summary>Whether requests are set up here. Apps check this first; when Enabled they skip any Seerr sign-in.</summary>
    [HttpGet("Status")]
    public async Task<ActionResult<object>> Status()
    {
        if (Key is null) { return new { Enabled = false, Reason = "No Seerr API key in the Huefin DJ or Jellyfin Enhanced plugin settings.", Source = SeerrBridge.Source }; }
        var (code, _) = await SeerrBridge.Send(HttpMethod.Get, "settings/main", null, null, log).ConfigureAwait(false);
        return code == 200
            ? new { Enabled = true, Reason = (string?)null, Source = SeerrBridge.Source }
            : new { Enabled = false, Reason = (string?)$"Seerr answered {code}. Check the address and API key.", Source = SeerrBridge.Source };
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
        var seerrId = await SeerrBridge.SeerrUser(jfId, name, log).ConfigureAwait(false);
        if (seerrId is null) { return StatusCode(StatusCodes.Status403Forbidden, "Couldn't add you to Seerr. Ask the server owner."); }

        string? body = null;
        if (HttpMethods.IsPost(Request.Method))
        {
            using var reader = new StreamReader(Request.Body, Encoding.UTF8);
            body = await reader.ReadToEndAsync().ConfigureAwait(false);
        }

        var method = HttpMethods.IsPost(Request.Method) ? HttpMethod.Post : HttpMethod.Get;
        var (code, text) = await SeerrBridge.Send(method, path + Request.QueryString.Value, body, seerrId, log).ConfigureAwait(false);
        if (code == 0) { return StatusCode(StatusCodes.Status502BadGateway, "Couldn't reach Seerr from the server."); }
        return new ContentResult { StatusCode = code, Content = text, ContentType = "application/json" };
    }
}
