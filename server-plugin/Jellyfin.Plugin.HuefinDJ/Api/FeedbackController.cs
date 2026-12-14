using System.ComponentModel.DataAnnotations;
using System.Net.Mime;
using System.Security.Claims;
using System.Text.Json;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;

namespace Jellyfin.Plugin.HuefinDJ.Api;

/// <summary>
/// Feedback from the people using Huefin on this server: bug reports, comments, anything, typed in the apps'
/// "Send feedback" screen. Kept in the plugin's data folder (feedback.json) and shown to the server's admins on the
/// Huefin DJ plugin page, so whoever runs the server reads what their own users wrote.
/// </summary>
[ApiController]
[Route("HuefinDJ/Feedback")]
[Authorize]
[Produces(MediaTypeNames.Application.Json)]
public class FeedbackController : ControllerBase
{
    private static readonly SemaphoreSlim Gate = new(1, 1);
    private static readonly JsonSerializerOptions Json = new() { WriteIndented = true };
    private const int MaxEntries = 2000;

    private static string FilePath => Path.Combine(Plugin.Instance!.DataFolderPath, "feedback.json");

    /// <summary>Send feedback. Body: { "Text": "...", "App": "Huefin for Apple TV", "Version": "0.4.98", "Device": "Living room", "Screen": "Player" }.</summary>
    [HttpPost]
    [ProducesResponseType(StatusCodes.Status204NoContent)]
    [ProducesResponseType(StatusCodes.Status400BadRequest)]
    public async Task<ActionResult> Send([FromBody, Required] FeedbackRequest request)
    {
        var text = request.Text?.Trim() ?? string.Empty;
        if (text.Length == 0) { return BadRequest("Nothing to send."); }
        if (text.Length > 5000) { text = text[..5000]; }

        var entry = new FeedbackEntry
        {
            Id = Guid.NewGuid().ToString("N"),
            Date = DateTime.UtcNow,
            UserName = User.FindFirstValue(ClaimTypes.Name) ?? User.Identity?.Name ?? "Someone",
            Text = text,
            App = Clip(request.App, 80),
            Version = Clip(request.Version, 40),
            Device = Clip(request.Device, 120),
            Screen = Clip(request.Screen, 120),
        };

        await Gate.WaitAsync().ConfigureAwait(false);
        try
        {
            var all = Load();
            all.Insert(0, entry);
            if (all.Count > MaxEntries) { all.RemoveRange(MaxEntries, all.Count - MaxEntries); }
            Save(all);
        }
        finally { Gate.Release(); }

        return NoContent();
    }

    /// <summary>Everything sent, newest first (admins only).</summary>
    [HttpGet]
    [Authorize(Policy = "RequiresElevation")]
    public ActionResult<IEnumerable<FeedbackEntry>> List() => Load();

    /// <summary>Mark an entry done, or not done again (admins only).</summary>
    [HttpPost("{id}/Done")]
    [Authorize(Policy = "RequiresElevation")]
    [ProducesResponseType(StatusCodes.Status204NoContent)]
    [ProducesResponseType(StatusCodes.Status404NotFound)]
    public async Task<ActionResult> SetDone([FromRoute] string id, [FromQuery] bool done = true)
    {
        await Gate.WaitAsync().ConfigureAwait(false);
        try
        {
            var all = Load();
            var e = all.FirstOrDefault(x => x.Id == id);
            if (e is null) { return NotFound(); }
            e.Done = done;
            Save(all);
        }
        finally { Gate.Release(); }

        return NoContent();
    }

    private static string? Clip(string? s, int max)
    {
        s = s?.Trim();
        return string.IsNullOrEmpty(s) ? null : (s.Length > max ? s[..max] : s);
    }

    private static List<FeedbackEntry> Load()
    {
        try
        {
            return System.IO.File.Exists(FilePath)
                ? JsonSerializer.Deserialize<List<FeedbackEntry>>(System.IO.File.ReadAllText(FilePath)) ?? new List<FeedbackEntry>()
                : new List<FeedbackEntry>();
        }
        catch (JsonException)
        {
            return new List<FeedbackEntry>();
        }
    }

    private static void Save(List<FeedbackEntry> all)
    {
        Directory.CreateDirectory(Path.GetDirectoryName(FilePath)!);
        var tmp = FilePath + ".tmp";
        System.IO.File.WriteAllText(tmp, JsonSerializer.Serialize(all, Json));
        System.IO.File.Move(tmp, FilePath, overwrite: true);
    }

    /// <summary>What an app sends.</summary>
    public sealed class FeedbackRequest
    {
        public string? Text { get; set; }

        public string? App { get; set; }

        public string? Version { get; set; }

        public string? Device { get; set; }

        public string? Screen { get; set; }
    }

    /// <summary>One piece of feedback as stored.</summary>
    public sealed class FeedbackEntry
    {
        public string Id { get; set; } = string.Empty;

        public DateTime Date { get; set; }

        public string UserName { get; set; } = string.Empty;

        public string Text { get; set; } = string.Empty;

        public string? App { get; set; }

        public string? Version { get; set; }

        public string? Device { get; set; }

        public string? Screen { get; set; }

        public bool Done { get; set; }
    }
}
