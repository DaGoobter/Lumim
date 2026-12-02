sub init()
    m.video = m.top.findNode("video")
    m.status = m.top.findNode("status")
    m.banner = m.top.findNode("banner")
    m.bannerText = m.top.findNode("bannerText")
    m.progress = m.top.findNode("progress")
    m.tune = m.top.findNode("tune")
    m.bannerTimer = m.top.findNode("bannerTimer")
    m.progress.observeField("fire", "onProgress")
    m.tune.observeField("fire", "onTune")
    m.bannerTimer.observeField("fire", "onBannerDone")
    m.video.observeField("state", "onState")
    m.channels = invalid
    m.target = invalid
    m.started = false
    m.closing = false
    m.forceConvert = false
    m.diary = []
end sub

sub note(s as String)
    m.diary.Push(s)
end sub

sub onTakeFocus()
    m.video.setFocus(true)
end sub

sub onParams()
    m.item = m.top.params.item
    m.startTicks = m.top.params.startTicks
    if m.startTicks = invalid then m.startTicks = 0
    m.isLive = m.item.Type = "TvChannel"
    load()
end sub

function bitrate() as Integer
    b = regRead("bitrate", "120000000").ToInt()
    ' Roku sticks that can't show 4K also can't keep up with huge streams.
    if Instr(1, CreateObject("roDeviceInfo").GetVideoMode(), "2160") = 0 and b > 40000000 then b = 40000000
    return b
end function

sub load()
    m.status.text = "Starting…"
    m.status.visible = true
    m.started = false
    body = {
        UserId: m.global.userId, DeviceProfile: deviceProfile(bitrate()), MaxStreamingBitrate: bitrate(),
        StartTimeTicks: m.startTicks, AutoOpenLiveStream: true,
        EnableDirectPlay: not m.isLive and not m.forceConvert, EnableDirectStream: not m.isLive and not m.forceConvert, EnableTranscoding: true,
        AllowVideoStreamCopy: true, AllowAudioStreamCopy: true
    }
    jfPost("Items/" + m.item.Id + "/PlaybackInfo", { userId: m.global.userId }, body, "info", "onInfo")
end sub

sub onInfo(e as Object)
    r = e.getData()
    if r.code <> 200 or r.json = invalid or r.json.MediaSources = invalid or r.json.MediaSources.Count() = 0
        fail("Couldn't start this title (" + r.code.ToStr() + ").")
        return
    end if
    src = r.json.MediaSources[0]
    m.src = src
    m.playSessionId = r.json.PlaySessionId
    m.liveStreamId = src.LiveStreamId
    server = m.global.server
    c = CreateObject("roSGNode", "ContentNode")
    name = m.item.Name
    if name = invalid then name = ""
    c.title = name
    if src.SupportsDirectPlay = true and not m.isLive and not m.forceConvert
        ext = LCase(src.Container)
        if Instr(1, ext, ",") > 0 then ext = ext.Split(",")[0]
        if ext = "mov" or ext = "m4v" then ext = "mp4"
        c.url = server + "/Videos/" + m.item.Id + "/stream." + ext + qs({ static: true, mediaSourceId: src.Id, PlaySessionId: m.playSessionId, deviceId: deviceId(), api_key: m.global.token })
        c.streamFormat = ext
        m.method = "DirectPlay"
        if m.startTicks > 0 then c.PlayStart = Int(m.startTicks / 10000000)
    else if src.TranscodingUrl <> invalid
        u = src.TranscodingUrl
        ' Start at the beginning of the stream and jump in Roku's player (the stream then covers the whole title).
        re = CreateObject("roRegex", "([?&])StartTimeTicks=\d+&?", "i")
        u = re.ReplaceAll(u, "\1")
        c.url = server + u
        c.streamFormat = "hls"
        m.method = "Transcode"
        if m.startTicks > 0 and not m.isLive then c.PlayStart = Int(m.startTicks / 10000000)
    else
        fail("Your server can't send this title to a Roku.")
        return
    end if
    if m.isLive then c.live = true
    ' Over https (your server's web address) Roku's player only plays when told which certificates to trust; and it
    ' sends Huefin's sign-in with every request, the same as the official Jellyfin app does.
    c.setCertificatesFile("common:/certs/ca-bundle.crt")
    c.InitClientCertificates()
    c.AddHeader("Authorization", authHeader())
    ' Text subtitles from the server, picked in Roku's own captions menu (★ → Accessibility).
    tracks = []
    if src.MediaStreams <> invalid
        for each s in src.MediaStreams
            if s.Type = "Subtitle" and s.DeliveryMethod = "External" and s.DeliveryUrl <> invalid
                lang = s.Language
                if lang = invalid then lang = "und"
                desc = s.DisplayTitle
                if desc = invalid then desc = lang
                tracks.Push({ TrackName: server + s.DeliveryUrl, Language: lang, Description: desc })
            end if
        end for
    end if
    if tracks.Count() > 0 then c.SubtitleTracks = tracks
    note(m.method + " · " + c.streamFormat + " · " + c.url)
    if src.TranscodeReasons <> invalid then note("server converts because: " + FormatJson(src.TranscodeReasons))
    note("container " + LCase(src.Container + "") + " · bitrate " + bitrate().ToStr())
    m.video.content = c
    m.video.control = "play"
    m.video.setFocus(true)
end sub

sub onState()
    st = m.video.state
    if st = "playing"
        m.status.visible = false
        if not m.started
            m.started = true
            report("Sessions/Playing")
            m.progress.control = "start"
        else
            report("Sessions/Playing/Progress")
        end if
    else if st = "paused"
        report("Sessions/Playing/Progress")
    else if st = "finished"
        if m.isLive then return
        stopAndLeave()
    else if st = "error"
        msg = m.video.errorMsg
        note("Roku player error " + m.video.errorCode.ToStr() + ": " + msg)
        if m.video.errorStr <> invalid then note("detail: " + m.video.errorStr)
        if m.video.errorInfo <> invalid then note("info: " + FormatJson(m.video.errorInfo))
        if m.method = "DirectPlay" and not m.forceConvert
            ' The Roku couldn't play the original file: ask the server to convert it instead.
            toast("The Roku couldn't play the original file; the server is converting it.")
            m.forceConvert = true
            if m.video.position > 1 then m.startTicks = Int(m.video.position) * 10000000&
            load()
        else
            name = m.item.Name
            if name = invalid then name = ""
            sendReport(name, "Roku couldn't play it", m.diary)
            fail("This title stopped playing (" + msg + ", code " + m.video.errorCode.ToStr() + ").")
        end if
    end if
end sub

sub report(path as String)
    if m.item = invalid then return
    ticks = 0&
    if m.video.position > 0 then ticks = Int(m.video.position) * 10000000&
    if m.isLive then ticks = 0&
    body = { ItemId: m.item.Id, PositionTicks: ticks, IsPaused: m.video.state = "paused", PlayMethod: m.method, CanSeek: not m.isLive }
    if m.src <> invalid then body.MediaSourceId = m.src.Id
    if m.playSessionId <> invalid then body.PlaySessionId = m.playSessionId
    if m.liveStreamId <> invalid then body.LiveStreamId = m.liveStreamId
    jfPost(path, invalid, body, "report", "onReported")
end sub

sub onReported(e as Object)
end sub

sub onProgress()
    report("Sessions/Playing/Progress")
end sub

sub endPlayback()
    m.progress.control = "stop"
    if m.started then report("Sessions/Playing/Stopped")
    if m.liveStreamId <> invalid then jfPost("LiveTv/LiveStreams/Close", { liveStreamId: m.liveStreamId }, invalid, "close", "onReported")
    if m.playSessionId <> invalid then startRequest(jfUrl("Videos/ActiveEncodings", { deviceId: deviceId(), playSessionId: m.playSessionId }), "DELETE", jfHeaders(), "{}", "enc", "onReported")
    m.video.control = "stop"
end sub

sub stopAndLeave()
    if m.closing then return
    m.closing = true
    endPlayback()
    m.top.action = { kind: "back" }
end sub

sub fail(text as String)
    m.status.text = text + "  Press Back to return."
    m.status.visible = true
end sub

' ---- Live TV: up / down change channel, like any TV ----

sub changeChannel(stepBy as Integer)
    if m.channels = invalid
        m.pendingStep = stepBy
        jfGet("LiveTv/Channels", { userId: m.global.userId, addCurrentProgram: true, limit: 1000 }, "channels", "onChannels")
        return
    end if
    n = m.channels.Count()
    if n = 0 then return
    from = m.item
    if m.target <> invalid then from = m.target
    i = 0
    for k = 0 to n - 1
        if m.channels[k].Id = from.Id then i = k
    end for
    j = ((i + stepBy) mod n + n) mod n
    m.target = m.channels[j]
    t = m.target
    text = ""
    if t.ChannelNumber <> invalid then text = t.ChannelNumber + "   "
    text = text + t.Name
    if t.CurrentProgram <> invalid and t.CurrentProgram.Name <> invalid then text = text + "   ·   " + t.CurrentProgram.Name
    m.bannerText.text = text
    m.banner.visible = true
    m.bannerTimer.control = "stop"
    m.bannerTimer.control = "start"
    m.tune.control = "stop"
    m.tune.control = "start"
end sub

sub onChannels(e as Object)
    r = e.getData()
    m.channels = []
    if r.code = 200 and r.json <> invalid then m.channels = r.json.Items
    if m.pendingStep <> invalid
        s = m.pendingStep
        m.pendingStep = invalid
        changeChannel(s)
    end if
end sub

sub onTune()
    if m.target = invalid or m.target.Id = m.item.Id then return
    t = m.target
    m.target = invalid
    endPlayback()
    m.item = t
    m.startTicks = 0
    m.src = invalid
    m.playSessionId = invalid
    m.liveStreamId = invalid
    load()
end sub

sub onBannerDone()
    m.banner.visible = false
end sub

function onKeyEvent(key as String, press as Boolean) as Boolean
    if not press then return false
    if key = "back"
        stopAndLeave()
        return true
    end if
    if m.isLive
        if key = "up"
            changeChannel(1)
            return true
        else if key = "down"
            changeChannel(-1)
            return true
        end if
    end if
    return false
end function
