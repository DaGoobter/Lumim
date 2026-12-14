using System.ComponentModel.DataAnnotations;
using System.Net.Mime;
using System.Reflection;
using System.Text.Json.Serialization;
using Jellyfin.Plugin.HuefinDJ.Tts;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;

namespace Jellyfin.Plugin.HuefinDJ.Api;

/// <summary>
/// The DJ voice for Huefin apps. Speech follows the OpenAI-style shape (POST .../v1/audio/speech) so apps can
/// treat it like any other voice service, with the user's Jellyfin sign-in instead of an API key.
/// </summary>
[ApiController]
[Route("HuefinDJ")]
[Authorize]
[Produces(MediaTypeNames.Application.Json)]
public class HuefinDJController : ControllerBase
{
    private readonly VoiceService voice;

    public HuefinDJController(VoiceService voice) => this.voice = voice;

    /// <summary>Is the voice installed and ready? Apps check this to switch the DJ to the server voice.</summary>
    [HttpGet("Status")]
    public ActionResult<object> Status()
    {
        var core = voice.Core;
        if (!core.IsReady && core.State is "not-downloaded" or "error")
        {
            voice.Warm();
        }

        var config = Plugin.Instance!.Configuration;
        return new
        {
            Version = Assembly.GetExecutingAssembly().GetName().Version?.ToString(),
            Engine = "kokoro",
            State = core.State,
            Ready = core.IsReady,
            Progress = Math.Round(core.Progress, 3),
            core.Error,
            config.DefaultVoice,
            config.DefaultSpeed,
            Voices = core.IsReady ? core.Voices : Array.Empty<string>(),
        };
    }

    /// <summary>Speak a line. Body: { "input": "...", "voice": "af_heart", "speed": 1.1, "response_format": "mp3" }.</summary>
    [HttpPost("v1/audio/speech")]
    [Produces("audio/mpeg", "audio/wav")]
    [ProducesResponseType(StatusCodes.Status200OK)]
    [ProducesResponseType(StatusCodes.Status400BadRequest)]
    [ProducesResponseType(StatusCodes.Status503ServiceUnavailable)]
    public async Task<ActionResult> Speak([FromBody, Required] SpeechRequest request, CancellationToken cancellationToken)
    {
        var text = request.Input?.Trim() ?? string.Empty;
        if (text.Length == 0)
        {
            return BadRequest("Nothing to say.");
        }

        if (text.Length > 2000)
        {
            text = text[..2000];
        }

        try
        {
            var (data, type) = await voice.SpeakAsync(text, request.Voice, request.Speed, request.ResponseFormat, cancellationToken).ConfigureAwait(false);
            return File(data, type);
        }
        catch (OperationCanceledException)
        {
            throw;
        }
        catch (Exception ex)
        {
            return StatusCode(StatusCodes.Status503ServiceUnavailable, "The DJ voice isn't ready: " + ex.Message);
        }
    }

    public sealed class SpeechRequest
    {
        [JsonPropertyName("input")]
        public string? Input { get; set; }

        [JsonPropertyName("voice")]
        public string? Voice { get; set; }

        [JsonPropertyName("speed")]
        public double? Speed { get; set; }

        [JsonPropertyName("response_format")]
        public string? ResponseFormat { get; set; }

        [JsonPropertyName("model")]
        public string? Model { get; set; }
    }
}
