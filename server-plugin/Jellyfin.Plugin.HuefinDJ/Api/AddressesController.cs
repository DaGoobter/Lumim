using System.Net.Mime;
using MediaBrowser.Common.Net;
using MediaBrowser.Controller.Configuration;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace Jellyfin.Plugin.HuefinDJ.Api;

/// <summary>
/// Tells signed-in Huefin apps the server's outside address, so one that signed in at home keeps working away from it.
/// Only ever what the server's owner typed in: never guessed from requests, which could be faked.
/// </summary>
[ApiController]
[Route("HuefinDJ/Addresses")]
[Authorize]
[Produces(MediaTypeNames.Application.Json)]
public class AddressesController : ControllerBase
{
    private readonly IServerConfigurationManager configuration;

    public AddressesController(IServerConfigurationManager configuration) => this.configuration = configuration;

    [HttpGet]
    public ActionResult<object> Get()
    {
        var address = Clean(Plugin.Instance!.Configuration.OutsideAddress);
        if (address is null)
        {
            // Jellyfin's own "Published Server URIs" (Networking), when that's filled in.
            address = configuration.GetNetworkConfiguration().PublishedServerUriBySubnet
                .Select(line => line.Split('=', 2))
                .Where(p => p.Length == 2 && p[0].Trim().ToLowerInvariant() is ("external" or "all"))
                .Select(p => Clean(p[1]))
                .FirstOrDefault(a => a is not null);
        }

        return new { Remote = address ?? string.Empty };
    }

    private static string? Clean(string? address)
    {
        var text = address?.Trim().TrimEnd('/');
        if (string.IsNullOrEmpty(text))
        {
            return null;
        }

        if (!text.Contains("://", StringComparison.Ordinal))
        {
            text = "https://" + text;
        }

        return Uri.TryCreate(text, UriKind.Absolute, out var uri) && (uri.Scheme == Uri.UriSchemeHttps || uri.Scheme == Uri.UriSchemeHttp)
            ? text
            : null;
    }
}
