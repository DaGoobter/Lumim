' Shared helpers for every screen: talking to Jellyfin and Seerr, pictures, and the TV's abilities.

function qs(q as Object) as String
    if q = invalid then return ""
    parts = []
    for each k in q
        v = q[k]
        if v <> invalid
            t = type(v)
            if t = "roBoolean" or t = "Boolean"
                if v then s = "true" else s = "false"
            else if t = "roInt" or t = "Integer" or t = "roInteger" or t = "LongInteger" or t = "roLongInteger"
                s = v.ToStr()
            else if t = "roFloat" or t = "Float" or t = "Double" or t = "roDouble"
                s = Str(v).Trim()
            else
                s = v
            end if
            parts.Push(k + "=" + s.EncodeUriComponent())
        end if
    end for
    if parts.Count() = 0 then return ""
    return "?" + parts.Join("&")
end function

function regRead(key as String, fallback = "" as String) as String
    sec = CreateObject("roRegistrySection", "huefin")
    if sec.Exists(key) then return sec.Read(key)
    return fallback
end function

sub regWrite(key as String, value as String)
    sec = CreateObject("roRegistrySection", "huefin")
    if value = "" then sec.Delete(key) else sec.Write(key, value)
    sec.Flush()
end sub

function deviceId() as String
    return CreateObject("roDeviceInfo").GetChannelClientId()
end function

function deviceName() as String
    info = CreateObject("roDeviceInfo")
    n = info.GetFriendlyName()
    if n = invalid or n = "" then n = "Roku"
    return n
end function

function authHeader() as String
    g = m.global
    h = "MediaBrowser Client=""Huefin"", Device=""" + deviceName().EncodeUriComponent() + """, DeviceId=""" + deviceId() + """, Version=""" + g.appVersion + """"
    if g.token <> "" then h = h + ", Token=""" + g.token + """"
    return h
end function

function jfUrl(path as String, q = invalid as Object) as String
    return m.global.server + "/" + path + qs(q)
end function

' Starts a request; handler is the name of a sub that receives the event (e.getData() is the response).
function startRequest(url as String, method as String, headers as Object, body as String, tag as String, handler as String) as Object
    t = CreateObject("roSGNode", "HttpTask")
    req = { url: url, method: method, tag: tag, auth: "", cookie: "" }
    if headers <> invalid
        if headers.DoesExist("Authorization") then req.auth = headers.Lookup("Authorization")
        if headers.DoesExist("Cookie") then req.cookie = headers.Lookup("Cookie")
    end if
    if body <> "" then req.body = body
    t.request = req
    t.observeField("response", handler)
    t.control = "RUN"
    if m.liveTasks = invalid then m.liveTasks = []
    m.liveTasks.Push(t)
    if m.liveTasks.Count() > 40 then m.liveTasks.Shift()
    return t
end function

' A problem report into the server's log folder (upload_Huefin_….log), like the other Huefin apps' reports.
sub sendReport(title as String, why as String, lines as Object)
    info = CreateObject("roDeviceInfo")
    text = "Huefin problem report · Roku (" + info.GetModelDisplayName() + ", " + info.GetModel() + ", Roku OS " + info.GetOSVersion().major + "." + info.GetOSVersion().minor + ") · build " + m.global.appVersion + chr(10)
    text = text + "Title: " + title + chr(10) + "What went wrong: " + why + chr(10) + chr(10) + lines.Join(chr(10)) + chr(10)
    re = CreateObject("roRegex", "(api_key|apikey|token)=[^&\s]*", "i")
    text = re.ReplaceAll(text, "\1=…")
    t = CreateObject("roSGNode", "HttpTask")
    t.request = { url: jfUrl("ClientLog/Document"), method: "POST", tag: "report", auth: authHeader(), cookie: "", body: text, contentType: "text/plain" }
    t.control = "RUN"
    if m.liveTasks = invalid then m.liveTasks = []
    m.liveTasks.Push(t)
end sub

function jfHeaders() as Object
    return { "Authorization": authHeader() }
end function

function jfGet(path as String, q as Object, tag as String, handler as String) as Object
    return startRequest(jfUrl(path, q), "GET", jfHeaders(), "", tag, handler)
end function

function jfPost(path as String, q as Object, body as Object, tag as String, handler as String) as Object
    text = ""
    if body <> invalid then text = FormatJson(body)
    if text = "" then text = "{}"
    return startRequest(jfUrl(path, q), "POST", jfHeaders(), text, tag, handler)
end function

' Seerr (requests) keeps its sign-in in a cookie, which Roku lets an app send itself.
' When the server's Huefin DJ plugin handles requests, calls go through Jellyfin with the normal sign-in.
function seerrCall(method as String, path as String, body as Object, tag as String, handler as String) as Object
    h = { "Accept": "application/json" }
    if m.global.seerrVia = true
        h["Authorization"] = authHeader()
        text = ""
        if body <> invalid then text = FormatJson(body)
        if method <> "GET" and text = "" then text = "{}"
        return startRequest(m.global.server + "/HuefinDJ/Seerr/api/" + path, method, h, text, tag, handler)
    end if
    if m.global.seerrCookie <> "" then h["Cookie"] = m.global.seerrCookie
    text = ""
    if body <> invalid then text = FormatJson(body)
    if method <> "GET" and text = "" then text = "{}"
    return startRequest(m.global.seerrBase + "/api/v1/" + path, method, h, text, tag, handler)
end function

function imageUrl(id as String, kind = "Primary" as String, width = 400 as Integer) as String
    return m.global.server + "/Items/" + id + "/Images/" + kind + "?maxWidth=" + width.ToStr() + "&quality=90"
end function

function posterFor(item as Object, landscape = false as Boolean) as String
    if item = invalid then return ""
    tags = item.ImageTags
    if landscape
        if item.ParentThumbItemId <> invalid then return imageUrl(item.ParentThumbItemId, "Thumb", 600)
        if tags <> invalid and tags.Thumb <> invalid then return imageUrl(item.Id, "Thumb", 600)
        if item.BackdropImageTags <> invalid and item.BackdropImageTags.Count() > 0 then return imageUrl(item.Id, "Backdrop", 600)
        if item.ParentBackdropItemId <> invalid then return imageUrl(item.ParentBackdropItemId, "Backdrop", 600)
        if tags <> invalid and tags.Primary <> invalid then return imageUrl(item.Id, "Primary", 600)
        return ""
    end if
    if item.Type = "Episode" and item.SeriesId <> invalid and item.SeriesPrimaryImageTag <> invalid then return imageUrl(item.SeriesId, "Primary", 400)
    if tags <> invalid and tags.Primary <> invalid then return imageUrl(item.Id, "Primary", 400)
    if item.SeriesId <> invalid then return imageUrl(item.SeriesId, "Primary", 400)
    return ""
end function

function tmdbPoster(path as Dynamic) as String
    if path = invalid or path = "" then return ""
    return "https://image.tmdb.org/t/p/w342" + path
end function

function episodeLabel(item as Object) as String
    if item = invalid or item.Type <> "Episode" then return ""
    s = ""
    if item.ParentIndexNumber <> invalid then s = "S" + item.ParentIndexNumber.ToStr()
    if item.IndexNumber <> invalid then s = s + ":E" + item.IndexNumber.ToStr()
    return s
end function

function itemSub(item as Object) as String
    if item.Type = "Episode"
        s = episodeLabel(item)
        if item.SeriesName <> invalid then s = item.SeriesName + "  " + s
        return s
    end if
    if item.Type = "TvChannel"
        if item.CurrentProgram <> invalid and item.CurrentProgram.Name <> invalid then return item.CurrentProgram.Name
        return ""
    end if
    if item.ProductionYear <> invalid then return item.ProductionYear.ToStr()
    return ""
end function

function makeItemNode(item as Object, landscape = false as Boolean) as Object
    n = CreateObject("roSGNode", "ContentNode")
    title = item.Name
    if title = invalid then title = ""
    if item.Type = "Episode" and item.SeriesName <> invalid then title = item.SeriesName
    n.title = title
    n.HDPosterUrl = posterFor(item, landscape)
    n.ShortDescriptionLine1 = itemSub(item)
    n.addFields({ item: item, progress: 0.0 })
    if item.UserData <> invalid and item.UserData.PlayedPercentage <> invalid then n.progress = item.UserData.PlayedPercentage / 100.0
    return n
end function

function formatTime(seconds as Integer) as String
    h = Int(seconds / 3600)
    mm = Int((seconds - h * 3600) / 60)
    s = seconds - h * 3600 - mm * 60
    out = ""
    if h > 0 then out = h.ToStr() + ":"
    if mm < 10 and h > 0 then out = out + "0"
    out = out + mm.ToStr() + ":"
    if s < 10 then out = out + "0"
    return out + s.ToStr()
end function

sub toast(text as String)
    m.global.toast = text
end sub

' What this Roku can play untouched; everything else the server converts to HLS.
function deviceProfile(maxBitrate as Integer) as Object
    di = CreateObject("roDeviceInfo")
    video = ["h264", "mpeg4"]
    for each c in ["hevc", "vp9", "av1"]
        r = di.CanDecodeVideo({ Codec: c })
        if r <> invalid and r.Result = true then video.Push(c)
    end for
    audio = ["aac", "mp3", "flac", "alac", "pcm_s16le", "lpcm", "opus", "vorbis"]
    for each c in ["ac3", "eac3", "dts"]
        r = di.CanDecodeAudio({ Codec: c })
        if r <> invalid and r.Result = true then audio.Push(c)
    end for
    vc = video.Join(",")
    ac = audio.Join(",")
    tvc = "h264"
    if video.Count() > 2 and video[2] = "hevc" then tvc = "hevc,h264"
    ' Converted sound: AAC always works; Dolby only when this Roku (or what it's plugged into) can play it.
    tac = ["aac"]
    for each c in ["ac3", "eac3"]
        r = di.CanDecodeAudio({ Codec: c })
        if r <> invalid and r.Result = true then tac.Push(c)
    end for
    ' The biggest picture this Roku shows: 4K models get 4K, the rest (Express and friends) 1080p.
    uhd = Instr(1, di.GetVideoMode(), "2160") > 0
    maxW = "1920"
    maxH = "1080"
    level = "42"
    if uhd
        maxW = "3840"
        maxH = "2160"
        level = "51"
    end if
    if not uhd and maxBitrate > 40000000 then maxBitrate = 40000000
    size = [
        { Condition: "LessThanEqual", Property: "Width", Value: maxW, IsRequired: true },
        { Condition: "LessThanEqual", Property: "Height", Value: maxH, IsRequired: true }
    ]
    h264 = [
        { Condition: "LessThanEqual", Property: "VideoLevel", Value: level, IsRequired: false },
        { Condition: "LessThanEqual", Property: "VideoBitDepth", Value: "8", IsRequired: false }
    ]
    h264.Append(size)
    return {
        Name: "Huefin for Roku",
        MaxStreamingBitrate: maxBitrate, MaxStaticBitrate: 200000000, MusicStreamingTranscodingBitrate: 192000,
        DirectPlayProfiles: [
            { Container: "mkv,webm", Type: "Video", VideoCodec: vc, AudioCodec: ac },
            { Container: "mp4,m4v,mov", Type: "Video", VideoCodec: vc, AudioCodec: ac },
            { Container: "mp3,aac,m4a,flac,wav", Type: "Audio" }
        ],
        TranscodingProfiles: [
            { Container: "ts", Type: "Video", VideoCodec: tvc, AudioCodec: tac.Join(","), Context: "Streaming", Protocol: "hls", MaxAudioChannels: "6", MinSegments: "1", BreakOnNonKeyFrames: true },
            { Container: "mp3", Type: "Audio", AudioCodec: "mp3", Context: "Streaming", Protocol: "http", MaxAudioChannels: "2" }
        ],
        ContainerProfiles: [],
        CodecProfiles: [
            { Type: "Video", Codec: "h264", Conditions: h264 },
            { Type: "Video", Codec: "hevc", Conditions: size },
            { Type: "Video", Codec: "vp9", Conditions: size },
            { Type: "Video", Codec: "av1", Conditions: size }
        ],
        SubtitleProfiles: [
            { Format: "srt", Method: "External" }, { Format: "subrip", Method: "External" },
            { Format: "vtt", Method: "External" }, { Format: "webvtt", Method: "External" },
            { Format: "ass", Method: "Encode" }, { Format: "ssa", Method: "Encode" },
            { Format: "pgssub", Method: "Encode" }, { Format: "dvdsub", Method: "Encode" }
        ]
    }
end function

' A keyboard on screen (Roku's standard one, which also takes voice entry).
function showKeyboard(title as String, text as String, secure as Boolean, handler as String) as Object
    d = CreateObject("roSGNode", "StandardKeyboardDialog")
    d.title = title
    d.buttons = ["OK", "Cancel"]
    d.text = text
    if secure
        if d.hasField("keyboardDomain") then d.keyboardDomain = "password"
        if d.hasField("textEditBox") and d.textEditBox <> invalid then d.textEditBox.secureMode = true
        if d.hasField("keyboard") and d.keyboard <> invalid and d.keyboard.textEditBox <> invalid then d.keyboard.textEditBox.secureMode = true
    end if
    d.observeField("buttonSelected", handler)
    m.top.getScene().dialog = d
    m.openDialog = d
    return d
end function

' A question with buttons. message: one line of text.
function showChoice(title as String, message as String, buttons as Object, handler as String) as Object
    d = CreateObject("roSGNode", "StandardMessageDialog")
    if d <> invalid
        d.message = [message]
    else
        d = CreateObject("roSGNode", "Dialog")
        d.message = message
    end if
    d.title = title
    d.buttons = buttons
    d.observeField("buttonSelected", handler)
    m.top.getScene().dialog = d
    m.openDialog = d
    return d
end function

sub closeDialog()
    if m.openDialog <> invalid
        m.openDialog.close = true
        m.openDialog = invalid
    end if
end sub

' ---- Huefin Rewind season: all of December (this year) and January (the year that just ended). ----

function rewindFeaturedYear() as Integer
    dt = CreateObject("roDateTime")
    dt.ToLocalTime()
    if dt.GetMonth() = 12 then return dt.GetYear()
    if dt.GetMonth() = 1 and dt.GetYear() - 1 >= 2026 then return dt.GetYear() - 1
    return 0
end function

' Years to offer, newest first: this year's Rewind (in season) and every finished one since 2026.
function rewindYears() as Object
    dt = CreateObject("roDateTime")
    dt.ToLocalTime()
    list = []
    f = rewindFeaturedYear()
    if f > 0 and f = dt.GetYear() then list.Push(f)
    y = dt.GetYear() - 1
    while y >= 2026
        list.Push(y)
        y = y - 1
    end while
    return list
end function
