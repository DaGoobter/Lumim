using MediaBrowser.Controller.MediaEncoding;
using MediaBrowser.Controller.Streaming;
using MediaBrowser.Model.Entities;
using Microsoft.Extensions.Logging;

namespace Jellyfin.Plugin.HuefinDJ.Hdr;

/// <summary>
/// Sits in front of Jellyfin's own transcode manager and passes everything straight through, except the command of a
/// stream that <see cref="HdrPlaylistFilter"/> marked as "keep HDR". Skipping, cleanup and throttling stay Jellyfin's.
/// </summary>
public sealed class HdrTranscodeManager : ITranscodeManager, IDisposable
{
    private readonly ITranscodeManager inner;
    private readonly ILogger<HdrTranscodeManager> logger;

    public HdrTranscodeManager(ITranscodeManager inner, ILogger<HdrTranscodeManager> logger)
    {
        this.inner = inner;
        this.logger = logger;
    }

    public Task<TranscodingJob> StartFfMpeg(
        StreamState state,
        string outputPath,
        string commandLineArguments,
        Guid userId,
        TranscodingJobType transcodingJobType,
        CancellationTokenSource cancellationTokenSource,
        string? workingDirectory = null)
    {
        var options = state.Request?.StreamOptions;
        if (options is not null && options.TryGetValue(HdrPlaylistFilter.KeepFlag, out var flag) && flag == "1")
        {
            var hlg = HdrPlaylistFilter.IsHlg(state.VideoStream);
            var changed = HdrCommand.KeepHdr(commandLineArguments, hlg);
            if (changed is null)
            {
                // The app was promised HDR. Sending standard color labelled as HDR would look badly wrong, so fail
                // here: the app then asks again for the normal stream.
                logger.LogWarning("Huefin HDR: this conversion can't keep HDR; the app will fall back");
                throw new InvalidOperationException("Huefin can't keep HDR for this stream.");
            }

            logger.LogInformation("Huefin HDR: keeping {Range} in the lighter stream", hlg ? "HLG" : "HDR10");
            commandLineArguments = changed;
        }

        return inner.StartFfMpeg(state, outputPath, commandLineArguments, userId, transcodingJobType, cancellationTokenSource, workingDirectory);
    }

    public TranscodingJob? GetTranscodingJob(string playSessionId) => inner.GetTranscodingJob(playSessionId);

    public TranscodingJob? GetTranscodingJob(string path, TranscodingJobType type) => inner.GetTranscodingJob(path, type);

    public void PingTranscodingJob(string playSessionId, bool? isUserPaused) => inner.PingTranscodingJob(playSessionId, isUserPaused);

    public Task KillTranscodingJobs(string deviceId, string? playSessionId, Func<string, bool> deleteFiles)
        => inner.KillTranscodingJobs(deviceId, playSessionId, deleteFiles);

    public void ReportTranscodingProgress(
        TranscodingJob job,
        StreamState state,
        TimeSpan? transcodingPosition,
        float? framerate,
        double? percentComplete,
        long? bytesTranscoded,
        int? bitRate)
        => inner.ReportTranscodingProgress(job, state, transcodingPosition, framerate, percentComplete, bytesTranscoded, bitRate);

    public TranscodingJob? OnTranscodeBeginRequest(string path, TranscodingJobType type) => inner.OnTranscodeBeginRequest(path, type);

    public void OnTranscodeEndRequest(TranscodingJob job) => inner.OnTranscodeEndRequest(job);

    public ValueTask<IDisposable> LockAsync(string outputPath, CancellationToken cancellationToken) => inner.LockAsync(outputPath, cancellationToken);

    public void Dispose() => (inner as IDisposable)?.Dispose();
}
