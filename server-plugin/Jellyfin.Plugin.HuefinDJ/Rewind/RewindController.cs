using System.Net.Mime;
using System.Security.Claims;
using System.Text.Json;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;

namespace Jellyfin.Plugin.HuefinDJ.Rewind;

/// <summary>Huefin Rewind for the signed-in person: GET HuefinDJ/Rewind/2026, and POST HuefinDJ/Rewind/Sharing?share=true.</summary>
[ApiController]
[Route("HuefinDJ/Rewind")]
[Authorize]
[Produces(MediaTypeNames.Application.Json)]
public class RewindController : ControllerBase
{
    private static readonly JsonSerializerOptions Json = new(JsonSerializerDefaults.Web);
    private readonly RewindService rewind;

    public RewindController(RewindService rewind) => this.rewind = rewind;

    private Guid? Me()
    {
        var v = User.FindFirstValue("Jellyfin-UserId");
        return Guid.TryParse(v, out var id) ? id : null;
    }

    [HttpGet("{year:int}")]
    [ProducesResponseType(StatusCodes.Status200OK)]
    public async Task<ActionResult> Get([FromRoute] int year)
    {
        if (Me() is not Guid me) { return Unauthorized(); }
        if (year < 2000 || year > DateTime.Now.Year + 1) { return BadRequest("No such year."); }
        var r = await rewind.GetAsync(me, year).ConfigureAwait(false);
        return Content(JsonSerializer.Serialize(r, Json), MediaTypeNames.Application.Json);
    }

    [HttpPost("Sharing")]
    [ProducesResponseType(StatusCodes.Status204NoContent)]
    public ActionResult Sharing([FromQuery] bool share)
    {
        if (Me() is not Guid me) { return Unauthorized(); }
        rewind.SetSharing(me, share);
        return NoContent();
    }
}
