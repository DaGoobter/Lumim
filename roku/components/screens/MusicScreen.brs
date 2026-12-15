' Music: plays a list of songs in order with Roku's Audio node, reports to the server like the video player,
' and shows the lyrics (GET /Audio/{id}/Lyrics; timed lines follow the song, plain ones you read with up / down).
sub init()
    m.audio = m.top.findNode("audio")
    m.art = m.top.findNode("art")
    m.backdrop = m.top.findNode("backdrop")
    m.songTitle = m.top.findNode("songTitle")
    m.artist = m.top.findNode("artist")
    m.album = m.top.findNode("album")
    m.bar = m.top.findNode("bar")
    m.posText = m.top.findNode("posText")
    m.durText = m.top.findNode("durText")
    m.queueText = m.top.findNode("queueText")
    m.buttons = m.top.findNode("buttons")
    m.lyrics = m.top.findNode("lyrics")
    m.lyricLines = m.top.findNode("lyricLines")
    m.status = m.top.findNode("status")
    m.tick = m.top.findNode("tick")
    m.progress = m.top.findNode("progress")
    m.buttons.buttons = ["Previous", "Play / Pause", "Next"]
    m.buttons.observeField("buttonSelected", "onButton")
    m.audio.observeField("state", "onState")
    m.tick.observeField("fire", "onTick")
    m.progress.observeField("fire", "onProgress")
    m.lines = []
    for i = 0 to 8
        lb = m.lyricLines.createChild("Label")
        lb.translation = [0, i * 96]
        lb.width = 640
        lb.height = 88
        lb.wrap = true
        lb.maxLines = 2
        lb.vertAlign = "center"
        f = CreateObject("roSGNode", "Font")
        f.uri = "pkg:/fonts/Sora-SemiBold.ttf"
        f.size = 26
        lb.font = f
        m.lines.Push(lb)
    end for
    m.queue = []
    m.index = 0
    m.started = false
    m.closing = false
    m.lyric = invalid
    m.lyricTop = 0
end sub

sub onTakeFocus()
    m.buttons.setFocus(true)
end sub

sub onParams()
    p = m.top.params
    m.queue = p.queue
    m.index = 0
    if p.index <> invalid then m.index = p.index
    if m.queue = invalid or m.queue.Count() = 0
        m.queue = [p.item]
        m.index = 0
    end if
    m.tick.control = "start"
    playCurrent()
end sub

function song() as Object
    return m.queue[m.index]
end function

function artistOf(it as Object) as String
    if it.AlbumArtist <> invalid and it.AlbumArtist <> "" then return it.AlbumArtist
    if it.Artists <> invalid and it.Artists.Count() > 0 then return it.Artists.Join(", ")
    return ""
end function

sub playCurrent()
    it = song()
    m.started = false
    m.lyric = invalid
    m.lyricTop = 0
    m.lyrics.visible = false
    m.status.text = ""
    name = it.Name
    if name = invalid then name = ""
    m.songTitle.text = name
    m.artist.text = artistOf(it)
    al = it.Album
    if al = invalid then al = ""
    m.album.text = al
    if m.queue.Count() > 1 then m.queueText.text = (m.index + 1).ToStr() + " of " + m.queue.Count().ToStr() else m.queueText.text = ""
    ' Artwork: the song's own picture, else its album's.
    pic = ""
    if it.ImageTags <> invalid and it.ImageTags.Primary <> invalid
        pic = imageUrl(it.Id, "Primary", 560)
    else if it.AlbumId <> invalid and it.AlbumPrimaryImageTag <> invalid
        pic = imageUrl(it.AlbumId, "Primary", 560)
    else if it.AlbumId <> invalid
        pic = imageUrl(it.AlbumId, "Primary", 560)
    end if
    m.art.uri = pic
    m.backdrop.uri = pic
    m.bar.width = 0
    m.posText.text = "0:00"
    m.durText.text = ""
    if it.RunTimeTicks <> invalid then m.durText.text = formatTime(Int(it.RunTimeTicks / 10000000))

    ' The original file when Roku plays it (MP3, AAC/M4A, FLAC, WAV); anything else the server turns into MP3.
    cont = ""
    if it.Container <> invalid then cont = LCase(it.Container)
    fmt = "mp3"
    want = "mp3"
    m.method = "Transcode"
    if cont = "mp3" or cont = "flac" or cont = "wav"
        fmt = cont
        want = cont
        m.method = "DirectPlay"
    else if cont = "m4a" or cont = "mp4" or cont = "aac"
        fmt = "mp4"
        if cont = "aac" then fmt = "aac"
        want = cont
        m.method = "DirectPlay"
    end if
    url = jfUrl("Audio/" + it.Id + "/universal", {
        UserId: m.global.userId, DeviceId: deviceId(), MaxStreamingBitrate: 320000000,
        Container: want, TranscodingContainer: "mp3", TranscodingProtocol: "http", AudioCodec: "mp3", api_key: m.global.token
    })
    c = CreateObject("roSGNode", "ContentNode")
    c.url = url
    c.streamFormat = fmt
    c.title = name
    c.setCertificatesFile("common:/certs/ca-bundle.crt")
    c.AddHeader("Authorization", authHeader())
    m.audio.content = c
    m.audio.control = "play"
    jfGet("Audio/" + it.Id + "/Lyrics", invalid, "lyr:" + it.Id, "onLyrics")
end sub

sub onState()
    if m.closing then return
    st = m.audio.state
    if st = "playing"
        m.status.text = ""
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
        if m.index + 1 < m.queue.Count()
            skipTo(m.index + 1)
        else
            leave()
        end if
    else if st = "error"
        nm = song().Name
        if nm = invalid then nm = ""
        sendReport(nm, "Roku couldn't play this song", ["Roku audio error " + m.audio.errorCode.ToStr() + ": " + m.audio.errorMsg])
        if m.index + 1 < m.queue.Count()
            toast("Couldn't play that song; playing the next one.")
            skipTo(m.index + 1)
        else
            m.status.text = "Couldn't play this song (" + m.audio.errorMsg + ")."
        end if
    end if
end sub

sub report(path as String)
    it = song()
    ticks = 0&
    if m.audio.position > 0 then ticks = Int(m.audio.position) * 10000000&
    body = { ItemId: it.Id, PositionTicks: ticks, IsPaused: m.audio.state = "paused", PlayMethod: m.method, CanSeek: true }
    jfPost(path, invalid, body, "report", "onReported")
end sub

sub onReported(e as Object)
end sub

sub onProgress()
    if m.audio.state = "playing" then report("Sessions/Playing/Progress")
end sub

sub endSong()
    m.progress.control = "stop"
    if m.started then report("Sessions/Playing/Stopped")
    m.started = false
    m.audio.control = "stop"
end sub

sub skipTo(i as Integer)
    if i < 0 or i >= m.queue.Count() then return
    endSong()
    m.index = i
    playCurrent()
end sub

sub leave()
    if m.closing then return
    endSong()
    m.closing = true
    m.tick.control = "stop"
    m.top.action = { kind: "back" }
end sub

sub togglePause()
    st = m.audio.state
    if st = "paused"
        m.audio.control = "resume"
    else if st = "playing" or st = "buffering"
        m.audio.control = "pause"
    end if
end sub

sub previousSong()
    ' A few seconds in, Previous starts this song again (like every music player).
    if m.audio.position > 5 or m.index = 0
        m.audio.seek = 0
    else
        skipTo(m.index - 1)
    end if
end sub

sub nextSong()
    if m.index + 1 < m.queue.Count() then skipTo(m.index + 1)
end sub

sub onButton()
    i = m.buttons.buttonSelected
    if i = 0
        previousSong()
    else if i = 1
        togglePause()
    else if i = 2
        nextSong()
    end if
end sub

sub onTick()
    if m.closing then return
    d = m.audio.duration
    it = song()
    if (d = invalid or d <= 0) and it.RunTimeTicks <> invalid then d = it.RunTimeTicks / 10000000.0
    p = m.audio.position
    if p = invalid then p = 0
    if d <> invalid and d > 0
        frac = p / d
        if frac > 1 then frac = 1
        m.bar.width = 980 * frac
        m.durText.text = formatTime(Int(d))
    end if
    m.posText.text = formatTime(Int(p))
    if m.lyric <> invalid and m.lyric.synced then showSynced(p)
end sub

' ---- Lyrics ----

sub onLyrics(e as Object)
    r = e.getData()
    if r.tag <> "lyr:" + song().Id then return
    if r.code <> 200 or r.json = invalid or r.json.Lyrics = invalid or r.json.Lyrics.Count() = 0
        ' No lyrics (404): nothing to show.
        m.lyrics.visible = false
        return
    end if
    texts = []
    starts = []
    synced = false
    ' A line that's only a web address is an uploader's ad stored in the music file, not lyrics.
    ad = CreateObject("roRegex", "^\s*(https?://|www\.|t\.me/)\S+\s*$", "i")
    for each l in r.json.Lyrics
        t = l.Text
        if t = invalid then t = ""
        if not ad.IsMatch(t)
            texts.Push(t)
            if l.Start <> invalid
                starts.Push(l.Start / 10000000.0)
                synced = true
            else
                starts.Push(-1.0)
            end if
        end if
    end for
    if texts.Count() = 0
        m.lyrics.visible = false
        return
    end if
    m.lyric = { texts: texts, starts: starts, synced: synced }
    m.lyricTop = 0
    m.lyrics.visible = true
    if synced then showSynced(m.audio.position) else showPlain()
end sub

' Timed lyrics: the line being sung in the middle, bright; the ones around it dimmer.
sub showSynced(p as Dynamic)
    ly = m.lyric
    if p = invalid then p = 0
    cur = -1
    n = ly.texts.Count()
    for i = 0 to n - 1
        s = ly.starts[i]
        if s >= 0 and s <= p then cur = i
    end for
    first = cur - 4
    for k = 0 to 8
        j = first + k
        lb = m.lines[k]
        if j >= 0 and j < n
            lb.text = ly.texts[j]
            if j = cur
                lb.color = "0xF6F4FFFF"
            else if j < cur
                lb.color = "0x6E6988FF"
            else
                lb.color = "0x9C97B5FF"
            end if
        else
            lb.text = ""
        end if
    end for
end sub

' Plain lyrics: nine lines at a time; up / down to read on.
sub showPlain()
    ly = m.lyric
    n = ly.texts.Count()
    for k = 0 to 8
        j = m.lyricTop + k
        lb = m.lines[k]
        lb.color = "0xE6E3F5FF"
        if j < n then lb.text = ly.texts[j] else lb.text = ""
    end for
end sub

sub scrollLyrics(by as Integer)
    if m.lyric = invalid or m.lyric.synced then return
    n = m.lyric.texts.Count()
    t = m.lyricTop + by
    if t > n - 9 then t = n - 9
    if t < 0 then t = 0
    m.lyricTop = t
    showPlain()
end sub

function onKeyEvent(key as String, press as Boolean) as Boolean
    if not press then return false
    if key = "back"
        leave()
        return true
    else if key = "play"
        togglePause()
        return true
    else if key = "fastforward"
        nextSong()
        return true
    else if key = "rewind"
        previousSong()
        return true
    else if key = "replay"
        p = m.audio.position - 10
        if p < 0 then p = 0
        m.audio.seek = p
        return true
    else if key = "up"
        scrollLyrics(-4)
        return true
    else if key = "down"
        scrollLyrics(4)
        return true
    end if
    return false
end function
