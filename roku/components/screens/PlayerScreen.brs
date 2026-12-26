' The player: Roku's Video node with Huefin's own controls (so every key reaches us).
sub init()
    m.video = m.top.findNode("video")
    m.videoHolder = m.top.findNode("videoHolder")
    m.status = m.top.findNode("status")
    m.banner = m.top.findNode("banner")
    m.bannerText = m.top.findNode("bannerText")
    m.chrome = m.top.findNode("chrome")
    m.chromeTitle = m.top.findNode("chromeTitle")
    m.chromeSub = m.top.findNode("chromeSub")
    m.chromeState = m.top.findNode("chromeState")
    m.timeline = m.top.findNode("timeline")
    m.segMarks = m.top.findNode("segMarks")
    m.chapMarks = m.top.findNode("chapMarks")
    m.bar = m.top.findNode("bar")
    m.knob = m.top.findNode("knob")
    m.posText = m.top.findNode("posText")
    m.durText = m.top.findNode("durText")
    m.hint = m.top.findNode("hint")
    m.options = m.top.findNode("options")
    m.optTitle = m.top.findNode("optTitle")
    m.optSub = m.top.findNode("optSub")
    m.optList = m.top.findNode("optList")
    m.still = m.top.findNode("still")
    m.stillWhat = m.top.findNode("stillWhat")
    m.stillButtons = m.top.findNode("stillButtons")
    m.stillCount = m.top.findNode("stillCount")
    m.skipBox = m.top.findNode("skipBox")
    m.skipText = m.top.findNode("skipText")
    m.upNext = m.top.findNode("upNext")
    m.upNextName = m.top.findNode("upNextName")
    m.upNextCount = m.top.findNode("upNextCount")
    m.pausedInfo = m.top.findNode("pausedInfo")
    m.pTitle = m.top.findNode("pTitle")
    m.pEp = m.top.findNode("pEp")
    m.pMeta = m.top.findNode("pMeta")
    m.pOver = m.top.findNode("pOver")
    m.pCast = m.top.findNode("pCast")
    m.thumbBox = m.top.findNode("thumbBox")
    m.thumbFrame = m.top.findNode("thumbFrame")
    m.thumbBg = m.top.findNode("thumbBg")
    m.thumbClip = m.top.findNode("thumbClip")
    m.thumbSheet = m.top.findNode("thumbSheet")
    m.thumbSheet.observeField("loadStatus", "onThumbLoaded")
    m.trick = invalid
    m.thumbCell = 0
    m.progress = m.top.findNode("progress")
    m.tune = m.top.findNode("tune")
    m.bannerTimer = m.top.findNode("bannerTimer")
    m.tick = m.top.findNode("tick")
    m.chromeTimer = m.top.findNode("chromeTimer")
    m.seekTimer = m.top.findNode("seekTimer")

    m.progress.observeField("fire", "onProgress")
    m.tune.observeField("fire", "onTune")
    m.bannerTimer.observeField("fire", "onBannerDone")
    m.tick.observeField("fire", "onTick")
    m.chromeTimer.observeField("fire", "onChromeDone")
    m.seekTimer.observeField("fire", "onSeekCommit")
    m.optList.observeField("itemSelected", "onOption")
    m.stillButtons.observeField("buttonSelected", "onStillButton")
    m.stillButtons.buttons = ["Continue", "Stop"]
    quietVideo(m.video)
    watchVideo()

    m.clock = CreateObject("roTimespan")
    m.clock.Mark()
    m.channels = invalid
    m.target = invalid
    m.started = false
    m.closing = false
    m.forceConvert = false
    m.audioIndex = invalid
    m.keepAudio = invalid
    ' Options → Quality: the streaming quality picked in the player, for this whole player session (invalid = Settings).
    m.sessionBitrate = invalid
    m.diary = []
    m.queue = invalid
    m.queueIndex = 0
    ' "Are you still watching?": episodes that started by themselves since the last key press, and when that was.
    m.autoInRow = 0
    m.lastInput = nowSecs()
    m.asking = false
    m.askReason = ""
    m.askSince = 0
    m.optionsOpen = false
    m.optActs = []
    ' "eps" while the Episodes list is up (left / right then switch season).
    m.optMode = ""
    m.seasons = invalid
    m.seasonsFor = ""
    m.seasonEps = {}
    m.epSeason = -1
    m.epShown = []
    m.chapters = []
    m.chapsDrawn = false
    m.seekTarget = -1.0
    m.seekAcc = 0
    m.seekSince = 0
    ' Sleep timer: when to stop (seconds on m.clock, -1 = off), or at the end of this title.
    m.sleepAt = -1
    m.sleepAtEnd = false
    m.segments = []
end sub

function nowSecs() as Integer
    return m.clock.TotalSeconds()
end function

' Huefin draws its own controls: Roku's player must never put up its own bar, trickplay strip or loading bars.
sub quietVideo(v as Object)
    v.enableUI = false
    v.enableTrickPlay = false
    v.trickPlayBarVisibilityAuto = false
    v.retrievingBarVisibilityAuto = false
    v.bufferingBarVisibilityAuto = false
end sub

sub watchVideo()
    m.video.observeField("state", "onState")
end sub

sub note(s as String)
    m.diary.Push(s)
end sub

sub onTakeFocus()
    restoreFocus()
end sub

sub restoreFocus()
    if m.asking
        m.stillButtons.setFocus(true)
    else if m.optionsOpen
        m.optList.setFocus(true)
    else
        m.top.setFocus(true)
    end if
end sub

sub onParams()
    p = m.top.params
    m.startTicks = p.startTicks
    if m.startTicks = invalid then m.startTicks = 0
    m.audioIndex = invalid
    ' The version picked on the title's page, for that title only (not the episodes after it).
    m.versionFor = invalid
    if p.mediaSourceId <> invalid and p.item <> invalid then m.versionFor = { itemId: p.item.Id, sourceId: p.mediaSourceId }
    if p.queue <> invalid and p.queue.Count() > 0
        m.queue = p.queue
        m.queueIndex = 0
        if p.index <> invalid then m.queueIndex = p.index
        m.item = m.queue[m.queueIndex]
    else
        m.item = p.item
    end if
    m.tick.control = "start"
    startItem()
end sub

' Everything that belongs to one title (a new episode starts here too).
sub startItem()
    m.isLive = m.item.Type = "TvChannel"
    m.nextEp = invalid
    m.showEps = invalid
    m.details = invalid
    m.pausedInfo.visible = false
    m.started = false
    m.seekTarget = -1.0
    m.seekAcc = 0
    m.chromeTitle.text = titleText(m.item)
    m.chromeSub.text = subText(m.item)
    if m.isLive
        m.hint.text = "Up / down: change channel     OK: what's on     *: options     Back: leave"
    else
        m.hint.text = "OK: pause     Left / right: skip back or ahead     Down or *: options     Back: leave"
    end if
    m.timeline.visible = not m.isLive
    ' Intro, recap and credits from the server (GET /MediaSegments/{id}); Up Next when the credits start.
    m.segments = []
    m.segsDrawn = false
    m.segMarks.removeChildrenIndex(m.segMarks.getChildCount(), 0)
    ' Chapters (from the item's details, Fields=Chapters): marks on the timeline and Options → Chapters.
    m.chapters = []
    m.chapsDrawn = false
    m.chapMarks.removeChildrenIndex(m.chapMarks.getChildCount(), 0)
    ' The whole show for the Episodes list: its seasons, and each season's episodes once opened (fresh per title,
    ' so what you just watched shows as watched).
    if m.seasons <> invalid and m.seasonsFor <> strOrEmpty(m.item.SeriesId) then m.seasons = invalid
    m.seasonEps = {}
    m.epSeason = -1
    m.epShown = []
    m.outroStart = -1.0
    m.skipSeg = invalid
    m.skipDone = {}
    m.skipBox.visible = false
    m.upNext.visible = false
    m.upNextHidden = false
    m.upNextFired = false
    m.upNextLeft = -1.0
    load()
    m.trick = invalid
    m.thumbBox.visible = false
    if not m.isLive
        jfGet("MediaSegments/" + m.item.Id, invalid, "seg:" + m.item.Id, "onSegments")
        jfGet("Users/" + m.global.userId + "/Items/" + m.item.Id, { fields: "Trickplay,People,Overview,Chapters" }, "trick:" + m.item.Id, "onTrickInfo")
    end if
    if m.item.Type = "Episode" and m.item.SeriesId <> invalid and m.queue = invalid
        jfGet("Shows/" + m.item.SeriesId + "/Episodes", { userId: m.global.userId, startItemId: m.item.Id, limit: 2, fields: "Overview" }, "next:" + m.item.Id, "onNextEp")
        ' The whole show, for Previous episode and the season's episode list.
        jfGet("Shows/" + m.item.SeriesId + "/Episodes", { userId: m.global.userId, fields: "Overview", enableUserData: "true" }, "eps:" + m.item.Id, "onShowEpisodes")
        if m.seasons = invalid then jfGet("Shows/" + m.item.SeriesId + "/Seasons", { userId: m.global.userId }, "seasons:" + m.item.SeriesId, "onSeasons")
    end if
end sub

sub onSeasons(e as Object)
    r = e.getData()
    if m.item = invalid or m.item.SeriesId = invalid or r.tag <> "seasons:" + m.item.SeriesId then return
    if r.code <> 200 or r.json = invalid or r.json.Items = invalid then return
    m.seasons = r.json.Items
    m.seasonsFor = m.item.SeriesId
    ' The list may already be open and waiting for them.
    if m.optionsOpen and m.optMode = "eps" then showEpisodeList()
end sub

sub onSeasonEpisodes(e as Object)
    r = e.getData()
    if m.item = invalid or m.seasons = invalid then return
    if Left(r.tag, 4) <> "sep:" then return
    sid = Mid(r.tag, 5)
    items = []
    if r.code = 200 and r.json <> invalid and r.json.Items <> invalid then items = r.json.Items
    m.seasonEps[sid] = items
    if m.optionsOpen and m.optMode = "eps" and m.epSeason >= 0 and m.epSeason < m.seasons.Count() and m.seasons[m.epSeason].Id = sid then showSeason(m.epSeason)
end sub

sub onShowEpisodes(e as Object)
    r = e.getData()
    if m.item = invalid or r.tag <> "eps:" + m.item.Id then return
    if r.code <> 200 or r.json = invalid or r.json.Items = invalid then return
    m.showEps = r.json.Items
end sub

' Where the current episode sits in the whole show's list (-1 if unknown).
function currentEpIndex() as Integer
    if m.showEps = invalid then return -1
    for i = 0 to m.showEps.Count() - 1
        if m.showEps[i].Id = m.item.Id then return i
    end for
    return -1
end function

function previousEpisode() as Dynamic
    k = currentEpIndex()
    if k > 0 then return m.showEps[k - 1]
    return invalid
end function

' ---- Paused: the story and cast, once the controls fade ----
sub showPausedInfo()
    d = m.details
    if d = invalid or m.isLive or m.closing or m.asking or m.optionsOpen then return
    if m.video.state <> "paused" then return
    if d.Type = "Episode"
        m.pTitle.text = strOrEmpty(d.SeriesName)
        ep = episodeLabel(d)
        if d.Name <> invalid then ep = ep + "   " + d.Name
        m.pEp.text = ep
    else
        m.pTitle.text = strOrEmpty(d.Name)
        m.pEp.text = ""
    end if
    meta = []
    if d.ProductionYear <> invalid then meta.Push(d.ProductionYear.ToStr())
    if d.OfficialRating <> invalid then meta.Push(d.OfficialRating)
    if d.RunTimeTicks <> invalid and d.RunTimeTicks > 0 then meta.Push(Int(d.RunTimeTicks / 600000000).ToStr() + " min")
    m.pMeta.text = meta.Join("    ")
    m.pOver.text = strOrEmpty(d.Overview)
    m.pCast.removeChildrenIndex(m.pCast.getChildCount(), 0)
    x = 0
    shown = 0
    if d.People <> invalid
        for each p in d.People
            if shown >= 6 then exit for
            if p.Type = "Actor" or p.Type = "GuestStar"
                g = m.pCast.createChild("Group")
                g.translation = [x, 0]
                bg = g.createChild("Rectangle")
                bg.width = 140
                bg.height = 140
                bg.color = "0xFFFFFF1F"
                if p.PrimaryImageTag <> invalid
                    pic = g.createChild("Poster")
                    pic.width = 140
                    pic.height = 140
                    pic.loadDisplayMode = "scaleToZoom"
                    pic.uri = imageUrl(p.Id, "Primary", 200)
                end if
                nm = g.createChild("Label")
                nm.translation = [0, 150]
                nm.width = 150
                nm.height = 30
                nm.color = "0xF6F4FFFF"
                nm.text = strOrEmpty(p.Name)
                nm.font = "font:SmallestBoldSystemFont"
                if p.Role <> invalid
                    rl = g.createChild("Label")
                    rl.translation = [0, 182]
                    rl.width = 150
                    rl.height = 28
                    rl.color = "0xB9B4D6FF"
                    rl.text = p.Role
                    rl.font = "font:SmallestSystemFont"
                end if
                x = x + 170
                shown = shown + 1
            end if
        end for
    end if
    m.pausedInfo.visible = true
end sub

' ---- Episodes: the whole show, a season at a time (left / right switch season) ----
sub showEpisodeList()
    if m.seasons = invalid
        if m.item.SeriesId <> invalid then jfGet("Shows/" + m.item.SeriesId + "/Seasons", { userId: m.global.userId }, "seasons:" + m.item.SeriesId, "onSeasons")
        m.epSeason = -1
        showOptionList("Episodes", ["Loading…"], ["none"])
        m.optMode = "eps"
        return
    end if
    if m.seasons.Count() = 0
        toast("This show has no seasons to list.")
        return
    end if
    ' Opens on the season that's playing.
    k = 0
    for i = 0 to m.seasons.Count() - 1
        s = m.seasons[i]
        if s.Id = m.item.SeasonId
            k = i
            exit for
        else if m.item.ParentIndexNumber <> invalid and s.IndexNumber = m.item.ParentIndexNumber
            k = i
        end if
    end for
    showSeason(k)
end sub

function seasonName(s as Object) as String
    if s.Name <> invalid and s.Name <> "" then return s.Name
    if s.IndexNumber <> invalid then return "Season " + s.IndexNumber.ToStr()
    return "Season"
end function

' One season's episodes, the playing one focused (fetched the first time, then kept until the next title).
sub showSeason(k as Integer)
    if m.seasons = invalid or k < 0 or k >= m.seasons.Count() then return
    m.epSeason = k
    season = m.seasons[k]
    title = seasonName(season)
    eps = m.seasonEps[season.Id]
    labels = []
    acts = []
    m.epShown = []
    focusAt = 0
    if eps = invalid
        jfGet("Shows/" + m.item.SeriesId + "/Episodes", { userId: m.global.userId, seasonId: season.Id, fields: "Overview", enableUserData: "true" }, "sep:" + season.Id, "onSeasonEpisodes")
        labels.Push("Loading…")
        acts.Push("none")
    else if eps.Count() = 0
        labels.Push("No episodes in this season.")
        acts.Push("none")
    else
        for i = 0 to eps.Count() - 1
            ep = eps[i]
            l = ""
            if ep.IndexNumber <> invalid then l = ep.IndexNumber.ToStr() + ". "
            l = l + strOrEmpty(ep.Name)
            if ep.Id = m.item.Id
                l = l + "  (playing)"
                focusAt = i
            else if ep.UserData <> invalid and ep.UserData.Played = true
                l = l + "  ✓"
            end if
            labels.Push(l)
            acts.Push("sep:" + i.ToStr())
            m.epShown.Push(ep)
        end for
    end if
    showOptionList(title, labels, acts, focusAt)
    m.optMode = "eps"
    ' The neighbouring seasons, so it's clear left / right go there.
    around = ""
    if k > 0 then around = "‹  " + seasonName(m.seasons[k - 1])
    if k + 1 < m.seasons.Count()
        if around <> "" then around = around + "      "
        around = around + seasonName(m.seasons[k + 1]) + "  ›"
    end if
    m.optSub.text = around
    m.optSub.visible = around <> ""
    if m.optSub.visible then m.optList.translation = [1240, 200]
end sub

sub switchSeason(dir as Integer)
    if m.seasons = invalid or m.epSeason < 0 then return
    k = m.epSeason + dir
    if k < 0 or k >= m.seasons.Count() then return
    showSeason(k)
end sub

sub playListedEpisode(ep as Object)
    if ep.Id = m.item.Id then return
    ticks = 0
    if ep.UserData <> invalid and ep.UserData.Played <> true and ep.UserData.PlaybackPositionTicks <> invalid then ticks = ep.UserData.PlaybackPositionTicks
    switchTo(ep, ticks)
end sub

' ---- Chapters ----
sub loadChapters(list as Dynamic)
    m.chapters = []
    m.chapsDrawn = false
    if list = invalid or type(list) <> "roArray" then return
    for each c in list
        if c.StartPositionTicks <> invalid
            m.chapters.Push({ name: strOrEmpty(c.Name), start: c.StartPositionTicks / 10000000.0 })
        end if
    end for
    ' One chapter is just the whole title: nothing to show.
    if m.chapters.Count() < 2 then m.chapters = []
end sub

' The chapter playing at p seconds (-1 before the first).
function chapterAt(p as Float) as Integer
    k = -1
    for i = 0 to m.chapters.Count() - 1
        if m.chapters[i].start <= p + 0.5 then k = i
    end for
    return k
end function

sub drawChapters(d as Float)
    m.chapsDrawn = true
    m.chapMarks.removeChildrenIndex(m.chapMarks.getChildCount(), 0)
    for each c in m.chapters
        if c.start > 0.5 and c.start < d
            r = m.chapMarks.createChild("Rectangle")
            r.translation = [1728 * c.start / d - 1, -4]
            r.width = 3
            r.height = 16
            r.color = "0xF6F4FFCC"
        end if
    end for
end sub

sub showChapterList()
    labels = []
    acts = []
    cur = chapterAt(m.video.position)
    if cur < 0 then cur = 0
    for i = 0 to m.chapters.Count() - 1
        c = m.chapters[i]
        nm = c.name
        if nm = "" then nm = "Chapter " + (i + 1).ToStr()
        l = formatTime(Int(c.start)) + "   " + nm
        if i = cur then l = l + "  (now)"
        labels.Push(l)
        acts.Push("chap:" + i.ToStr())
    end for
    showOptionList("Chapters", labels, acts, cur)
end sub

function titleText(it as Object) as String
    t = it.Name
    if t = invalid then t = ""
    if it.Type = "Episode" and it.SeriesName <> invalid then t = it.SeriesName
    return t
end function

function subText(it as Object) as String
    if it.Type = "Episode"
        s = episodeLabel(it)
        if it.Name <> invalid then s = s + "   " + it.Name
        return s
    end if
    if it.Type = "TvChannel"
        s = ""
        if it.ChannelNumber <> invalid then s = it.ChannelNumber + "   "
        if it.CurrentProgram <> invalid and it.CurrentProgram.Name <> invalid then s = s + it.CurrentProgram.Name
        return s
    end if
    if it.ProductionYear <> invalid then return it.ProductionYear.ToStr()
    return ""
end function

sub onNextEp(e as Object)
    r = e.getData()
    if m.item = invalid or r.tag <> "next:" + m.item.Id then return
    if r.code <> 200 or r.json = invalid or r.json.Items = invalid then return
    for each it in r.json.Items
        if it.Id <> m.item.Id
            m.nextEp = it
            exit for
        end if
    end for
end sub

sub onSegments(e as Object)
    r = e.getData()
    if m.item = invalid or r.tag <> "seg:" + m.item.Id then return
    if r.code <> 200 or r.json = invalid or r.json.Items = invalid then return
    list = []
    for each s in r.json.Items
        if s.Type <> invalid and s.StartTicks <> invalid and s.EndTicks <> invalid
            seg = { kind: s.Type, start: s.StartTicks / 10000000.0, finish: s.EndTicks / 10000000.0 }
            if seg.finish > seg.start then list.Push(seg)
            if seg.kind = "Outro" and seg.start > 0 and m.outroStart < 0 then m.outroStart = seg.start
        end if
    end for
    m.segments = list
    m.segsDrawn = false
end sub

' Trickplay: { mediaSourceId: { width: { Width, Height, TileWidth, TileHeight, ThumbnailCount, Interval } } }.
' The smallest size is plenty for a 320-wide picture and kinder to the Roku's memory.
sub onTrickInfo(e as Object)
    r = e.getData()
    if m.item = invalid or r.tag <> "trick:" + m.item.Id then return
    if r.code = 200 and r.json <> invalid
        m.details = r.json
        loadChapters(r.json.Chapters)
    end if
    if r.code <> 200 or r.json = invalid or r.json.Trickplay = invalid then return
    best = invalid
    bestSource = ""
    for each sid in r.json.Trickplay
        sizes = r.json.Trickplay[sid]
        if type(sizes) = "roAssociativeArray"
            for each w in sizes
                t = sizes[w]
                ok = type(t) = "roAssociativeArray" and t.Width <> invalid and t.Height <> invalid and t.TileWidth <> invalid and t.TileHeight <> invalid and t.Interval <> invalid
                if ok and t.Width > 0 and t.Height > 0 and t.TileWidth > 0 and t.TileHeight > 0 and t.Interval > 0
                    if best = invalid or t.Width < best.Width
                        best = t
                        bestSource = sid
                    end if
                end if
            end for
        end if
    end for
    if best = invalid then return
    m.trick = { width: best.Width, height: best.Height, cols: best.TileWidth, rows: best.TileHeight, interval: best.Interval, count: best.ThumbnailCount, sourceId: bestSource }
    dispW = 320
    dispH = Int(best.Height * dispW / best.Width)
    m.trick.dispW = dispW
    m.trick.dispH = dispH
    m.thumbFrame.width = dispW + 8
    m.thumbFrame.height = dispH + 8
    m.thumbBg.width = dispW
    m.thumbBg.height = dispH
    m.thumbClip.clippingRect = [0, 0, dispW, dispH]
end sub

sub showThumb(sec as Dynamic)
    tp = m.trick
    if tp = invalid
        m.thumbBox.visible = false
        return
    end if
    frame = Int(sec * 1000 / tp.interval)
    if tp.count <> invalid and tp.count > 0 and frame > tp.count - 1 then frame = tp.count - 1
    if frame < 0 then frame = 0
    per = tp.cols * tp.rows
    tile = Int(frame / per)
    m.thumbCell = frame - tile * per
    url = m.global.server + "/Videos/" + m.item.Id + "/Trickplay/" + tp.width.ToStr() + "/" + tile.ToStr() + ".jpg" + qs({ mediaSourceId: tp.sourceId, ApiKey: m.global.token })
    if m.thumbSheet.uri <> url
        m.thumbSheet.visible = false
        m.thumbSheet.uri = url
    else
        placeThumb()
    end if
    d = totalSecs()
    frac = 0.0
    if d > 0 then frac = sec / d
    x = 96 + 1728 * frac - tp.dispW / 2
    if x < 96 then x = 96
    if x > 1824 - tp.dispW then x = 1824 - tp.dispW
    m.thumbBox.translation = [x, 866 - tp.dispH - 40]
    m.thumbBox.visible = true
end sub

sub onThumbLoaded()
    if m.thumbSheet.loadStatus = "ready" then placeThumb()
end sub

' Scales the whole sheet so one picture is 320 wide, then slides it so the wanted picture sits in the window.
sub placeThumb()
    tp = m.trick
    if tp = invalid or m.thumbSheet.loadStatus <> "ready" then return
    bw = m.thumbSheet.bitmapWidth
    bh = m.thumbSheet.bitmapHeight
    if bw = invalid or bh = invalid or bw <= 0 or bh <= 0 then return
    k = tp.dispW / tp.width
    m.thumbSheet.width = bw * k
    m.thumbSheet.height = bh * k
    col = m.thumbCell mod tp.cols
    row = Int(m.thumbCell / tp.cols)
    m.thumbSheet.translation = [-col * tp.dispW, -row * tp.dispH]
    m.thumbSheet.visible = true
end sub

' The episode (or playlist entry) after this one, if there is one.
function nextItem() as Dynamic
    if m.queue <> invalid
        if m.queueIndex + 1 < m.queue.Count() then return m.queue[m.queueIndex + 1]
        return invalid
    end if
    return m.nextEp
end function

function bitrate() as Integer
    b = regRead("bitrate", "120000000").ToInt()
    if m.sessionBitrate <> invalid then b = m.sessionBitrate
    ' Roku sticks that can't show 4K also can't keep up with huge streams.
    if Instr(1, CreateObject("roDeviceInfo").GetVideoMode(), "2160") = 0 and b > 40000000 then b = 40000000
    return b
end function

' Live channels are 1080p at most and get converted on the fly; 10 Mbps keeps them looking good while being
' far easier on the Roku and on the home internet upload (it asked for nearly 20 Mbps before).
function liveBitrate() as Integer
    b = bitrate()
    if b > 10000000 then b = 10000000
    return b
end function

function requestBitrate() as Integer
    if m.isLive then return liveBitrate()
    return bitrate()
end function

sub load()
    m.status.text = "Starting…"
    m.status.visible = true
    m.started = false
    body = {
        UserId: m.global.userId, DeviceProfile: deviceProfile(requestBitrate()), MaxStreamingBitrate: requestBitrate(),
        StartTimeTicks: m.startTicks, AutoOpenLiveStream: true,
        EnableDirectPlay: not m.isLive and not m.forceConvert, EnableDirectStream: not m.isLive and not m.forceConvert, EnableTranscoding: true,
        AllowVideoStreamCopy: true, AllowAudioStreamCopy: true
    }
    if m.versionFor <> invalid and m.versionFor.itemId = m.item.Id then body.MediaSourceId = m.versionFor.sourceId
    ' The sound track to send when the server converts (a converted stream carries only that one track).
    if m.audioIndex <> invalid then body.AudioStreamIndex = m.audioIndex
    jfPost("Items/" + m.item.Id + "/PlaybackInfo", { userId: m.global.userId }, body, "info:" + m.item.Id, "onInfo")
end sub

sub onInfo(e as Object)
    r = e.getData()
    if m.closing or m.item = invalid or r.tag <> "info:" + m.item.Id then return
    if r.code <> 200 or r.json = invalid or r.json.MediaSources = invalid or r.json.MediaSources.Count() = 0
        fail("Couldn't start this title (" + r.code.ToStr() + ").")
        return
    end if
    src = r.json.MediaSources[0]
    if m.versionFor <> invalid and m.versionFor.itemId = m.item.Id
        for each s in r.json.MediaSources
            if s.Id = m.versionFor.sourceId then src = s
        end for
    end if
    m.src = src
    m.playSessionId = r.json.PlaySessionId
    m.liveStreamId = src.LiveStreamId
    ' When the server converts, it sends one sound track: the file's default unless we ask. Many files put a dubbed
    ' track first (e.g. Russian before English), so ask for the remembered track or the Roku's own language instead.
    willConvert = not (src.SupportsDirectPlay = true and not m.isLive and not m.forceConvert) and src.TranscodingUrl <> invalid
    if willConvert and not m.isLive and m.audioIndex = invalid
        pick = preferredServerAudio(src)
        if pick >= 0 and pick <> currentServerAudio(src)
            note("asking the server for sound track " + pick.ToStr() + " instead of the file's default")
            m.audioIndex = pick
            load()
            return
        end if
    end if
    ' Options → Quality below the file's own bitrate: the original file would look the same, so the server converts.
    if m.sessionBitrate <> invalid and not m.isLive and not m.forceConvert and src.SupportsDirectPlay = true and src.Bitrate <> invalid
        if src.Bitrate > requestBitrate()
            note("quality " + requestBitrate().ToStr() + " is below the file's " + src.Bitrate.ToStr() + ": asking the server to convert")
            m.forceConvert = true
            load()
            return
        end if
    end if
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
    c.AddHeader("Authorization", authHeader())
    ' Text subtitles from the server, picked in Options → Subtitles.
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
    note("container " + LCase(src.Container + "") + " · bitrate " + requestBitrate().ToStr())
    m.video.content = c
    m.video.control = "play"
    restoreFocus()
end sub

sub onState()
    if m.closing then return
    st = m.video.state
    if st = "playing"
        m.pausedInfo.visible = false
        m.status.visible = false
        if not m.started
            m.started = true
            applyRememberedTracks()
            report("Sessions/Playing")
            m.progress.control = "start"
            showChrome()
        else
            report("Sessions/Playing/Progress")
        end if
    else if st = "buffering"
        if m.started
            m.status.text = "Loading…"
            m.status.visible = true
        end if
    else if st = "paused"
        report("Sessions/Playing/Progress")
        if not m.asking then showChrome()
    else if st = "finished"
        if m.isLive then return
        onFinished()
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

' The end of a title: the next episode starts by itself (after three in a row nobody touched the remote, we ask first).
sub onFinished()
    m.upNext.visible = false
    m.skipBox.visible = false
    if m.sleepAtEnd
        m.sleepAtEnd = false
        stopAndLeave()
        return
    end if
    if nextItem() <> invalid and not m.upNextHidden
        autoNext()
    else
        stopAndLeave()
    end if
end sub

sub autoNext()
    if m.asking or m.closing then return
    ' Ask only after 3 episodes in a row AND 2 hours with no button press (short sitcoms would trigger it after an hour).
    if m.autoInRow >= 3 and nowSecs() - m.lastInput >= 2 * 3600
        askStillWatching("next")
        return
    end if
    m.autoInRow = m.autoInRow + 1
    playNext()
end sub

sub playNext()
    nxt = nextItem()
    if nxt = invalid
        stopAndLeave()
        return
    end if
    if m.queue <> invalid then m.queueIndex = m.queueIndex + 1
    ticks = 0
    if nxt.UserData <> invalid and nxt.UserData.Played <> true and nxt.UserData.PlaybackPositionTicks <> invalid then ticks = nxt.UserData.PlaybackPositionTicks
    switchTo(nxt, ticks)
end sub

sub playPrevious()
    if m.queue = invalid or m.queueIndex <= 0 then return
    m.queueIndex = m.queueIndex - 1
    switchTo(m.queue[m.queueIndex], 0)
end sub

' Swap what's playing without leaving the player.
sub switchTo(it as Object, ticks as Dynamic)
    wasLive = m.isLive
    endPlayback()
    ' Live TV: a brand-new player for the new channel, so nothing keeps asking for the old channel's stream.
    if wasLive then freshVideo()
    closeOptions()
    m.chrome.visible = false
    m.item = it
    m.startTicks = ticks
    m.src = invalid
    m.playSessionId = invalid
    m.liveStreamId = invalid
    m.forceConvert = false
    ' A new title starts with its own sound choice; switching the sound of this one keeps the track just picked.
    m.audioIndex = m.keepAudio
    m.keepAudio = invalid
    m.diary = []
    startItem()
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
    if m.video.state = "playing" then report("Sessions/Playing/Progress")
end sub

' Tells the server we stopped, closes a live stream and any conversion, and stops the player.
sub endPlayback()
    m.progress.control = "stop"
    m.seekTimer.control = "stop"
    if m.started then report("Sessions/Playing/Stopped")
    m.started = false
    if m.liveStreamId <> invalid then jfPost("LiveTv/LiveStreams/Close", { liveStreamId: m.liveStreamId }, invalid, "close", "onReported")
    if m.playSessionId <> invalid then startRequest(jfUrl("Videos/ActiveEncodings", { deviceId: deviceId(), playSessionId: m.playSessionId }), "DELETE", jfHeaders(), "{}", "enc", "onReported")
    m.liveStreamId = invalid
    m.playSessionId = invalid
    m.video.control = "stop"
end sub

' Drops the player (and whatever it was loading) and puts a new one in its place.
sub freshVideo()
    old = m.video
    old.unobserveField("state")
    old.control = "stop"
    old.content = invalid
    m.videoHolder.removeChild(old)
    v = m.videoHolder.createChild("Video")
    v.width = 1920
    v.height = 1080
    quietVideo(v)
    m.video = v
    watchVideo()
end sub

sub stopAndLeave()
    if m.closing then return
    endPlayback()
    m.video.unobserveField("state")
    m.video.content = invalid
    m.closing = true
    m.tick.control = "stop"
    m.chromeTimer.control = "stop"
    m.still.visible = false
    m.asking = false
    m.top.action = { kind: "back" }
end sub

sub fail(text as String)
    m.status.text = text + "  Press Back to return."
    m.status.visible = true
end sub

' ---- The clock: still watching ----

sub onTick()
    if m.closing then return
    t = nowSecs()
    if m.asking
        remaining = 60 - (t - m.askSince)
        if remaining <= 0
            ' Nobody answered: stop properly and leave.
            stopAndLeave()
            return
        end if
        m.stillCount.text = "Stopping in " + remaining.ToStr() + " s"
        return
    end if
    ' Live TV: three hours without a key press.
    if m.isLive and m.started and t - m.lastInput >= 3 * 3600
        askStillWatching("live")
        return
    end if
    if m.sleepAt >= 0 and t >= m.sleepAt
        m.sleepAt = -1
        sleepNow()
        return
    end if
    if not m.isLive and m.started
        p = m.video.position
        checkUpNext(p)
        if m.closing or m.asking then return
        checkSkip(p)
    end if
    if m.chrome.visible then renderChrome()
end sub

' Where the credits start: the server's marker, else the last 15 seconds (then the next one only starts at the real end).
function creditsStart(d as Float) as Float
    if m.outroStart >= 0 then return m.outroStart
    if d > 120 then return d - 15
    return -1.0
end function

sub checkUpNext(p as Float)
    n = nextItem()
    d = totalSecs()
    at = creditsStart(d)
    if n = invalid or m.upNextHidden or m.upNextFired or m.sleepAtEnd or at < 0 or p < at
        m.upNext.visible = false
        return
    end if
    if not m.upNext.visible
        nm = titleText(n)
        if n.Type = "Episode"
            nm = episodeLabel(n)
            if n.Name <> invalid then nm = nm + "   " + n.Name
        end if
        m.upNextName.text = nm
        m.upNext.visible = true
        m.upNextLeft = 10.0
    end if
    if m.outroStart >= 0
        ' With a credits marker: ten seconds, then the next one.
        if m.video.state = "playing" then m.upNextLeft = m.upNextLeft - 0.5
        if m.upNextLeft <= 0
            m.upNext.visible = false
            m.upNextFired = true
            autoNext()
            return
        end if
        secs = Int(m.upNextLeft + 0.99)
    else
        secs = Int(d - p + 0.99)
        if secs < 0 then secs = 0
    end if
    m.upNextCount.text = "Starts in " + secs.ToStr() + " s"
end sub

sub checkSkip(p as Float)
    seg = invalid
    for each s in m.segments
        k = s.kind
        skippable = (k = "Intro" or k = "Recap" or k = "Preview" or k = "Commercial" or (k = "Outro" and not m.upNext.visible))
        if skippable and p >= s.start and p < s.finish - 1 and m.skipDone[segKey(s)] = invalid then seg = s
    end for
    m.skipSeg = seg
    if seg = invalid
        m.skipBox.visible = false
        return
    end if
    k = seg.kind
    if k = "Recap"
        m.skipText.text = "Skip Recap"
    else if k = "Preview"
        m.skipText.text = "Skip Preview"
    else if k = "Commercial"
        m.skipText.text = "Skip Ad"
    else if k = "Outro"
        m.skipText.text = "Skip Credits"
    else
        m.skipText.text = "Skip Intro"
    end if
    m.skipBox.visible = true
end sub

function segKey(s as Object) as String
    return s.kind + Str(Int(s.start))
end function

sub doSkip()
    seg = m.skipSeg
    if seg = invalid then return
    m.skipDone[segKey(seg)] = true
    m.skipSeg = invalid
    m.skipBox.visible = false
    target = seg.finish
    d = totalSecs()
    if d > 2 and target > d - 1 then target = d - 1
    seekTo(target)
end sub

sub drawSegments(d as Float)
    m.segsDrawn = true
    m.segMarks.removeChildrenIndex(m.segMarks.getChildCount(), 0)
    for each s in m.segments
        if s.kind = "Intro" or s.kind = "Recap" or s.kind = "Outro"
            r = m.segMarks.createChild("Rectangle")
            r.translation = [1728 * s.start / d, 0]
            w = 1728 * (s.finish - s.start) / d
            if w < 4 then w = 4
            r.width = w
            r.height = 8
            r.color = "0xFFD27ACC"
        end if
    end for
end sub

' The sleep timer ran out: a film or episode pauses (and keeps its place); Live TV stops and closes the channel.
sub sleepNow()
    if m.isLive
        toast("Sleep timer: Live TV stopped.")
        stopAndLeave()
        return
    end if
    if m.video.state = "playing" or m.video.state = "buffering" then m.video.control = "pause"
    showChrome()
    toast("Sleep timer: paused.")
end sub

function sleepLabel() as String
    if m.sleepAtEnd
        if m.item.Type = "Episode" then return "Sleep timer: end of this episode"
        return "Sleep timer: end of this video"
    end if
    if m.sleepAt < 0 then return "Sleep timer: off"
    mins = Int((m.sleepAt - nowSecs() + 59) / 60)
    if mins < 1 then mins = 1
    if mins = 1 then return "Sleep timer: 1 minute left"
    return "Sleep timer: " + mins.ToStr() + " minutes left"
end function

sub askStillWatching(reason as String)
    m.asking = true
    m.askReason = reason
    m.askSince = nowSecs()
    closeOptions()
    m.chrome.visible = false
    if reason = "next"
        n = nextItem()
        what = ""
        if n <> invalid
            what = "Next: " + titleText(n)
            if n.Type = "Episode" then what = what + "   " + episodeLabel(n)
        end if
        m.stillWhat.text = what
        if m.video.state = "playing" then m.video.control = "pause"
    else
        m.stillWhat.text = titleText(m.item)
    end if
    m.stillCount.text = "Stopping in 60 s"
    m.still.visible = true
    m.stillButtons.setFocus(true)
end sub

sub onStillButton()
    answerStill(m.stillButtons.buttonSelected = 0)
end sub

sub answerStill(keepWatching as Boolean)
    if not m.asking then return
    m.asking = false
    m.still.visible = false
    m.autoInRow = 0
    m.lastInput = nowSecs()
    if not keepWatching
        stopAndLeave()
        return
    end if
    m.top.setFocus(true)
    if m.askReason = "next"
        playNext()
    else if m.video.state = "paused"
        m.video.control = "resume"
    end if
end sub

' ---- Controls ----

' The controls show on any key and hide by themselves after 5 seconds without one, paused or not.
sub showChrome()
    m.pausedInfo.visible = false
    m.chrome.visible = true
    renderChrome()
    restartChromeTimer()
end sub

sub restartChromeTimer()
    m.chromeTimer.control = "stop"
    m.chromeTimer.duration = 5
    m.chromeTimer.control = "start"
end sub

sub onChromeDone()
    ' Only kept up while picking a spot or while the options are open (the 5 seconds start again when they close).
    if m.seekTarget >= 0 or m.optionsOpen
        restartChromeTimer()
        return
    end if
    m.chrome.visible = false
    m.thumbBox.visible = false
    showPausedInfo()
end sub

function totalSecs() as Float
    d = m.video.duration
    if d <> invalid and d > 0 then return d
    if m.item <> invalid and m.item.RunTimeTicks <> invalid then return m.item.RunTimeTicks / 10000000.0
    return 0.0
end function

sub renderChrome()
    st = m.video.state
    if st = "paused" then m.chromeState.text = "Paused" else m.chromeState.text = ""
    if m.isLive
        m.posText.text = "Live"
        m.durText.text = ""
        return
    end if
    d = totalSecs()
    p = m.video.position
    if m.seekTarget >= 0 then p = m.seekTarget
    frac = 0.0
    if d > 0 then frac = p / d
    if frac < 0 then frac = 0.0
    if frac > 1 then frac = 1.0
    m.bar.width = 1728 * frac
    m.knob.translation = [1728 * frac - 3, -8]
    m.posText.text = formatTime(Int(p))
    if d > 0 then m.durText.text = formatTime(Int(d)) else m.durText.text = ""
    if not m.segsDrawn and d > 0 and m.segments.Count() > 0 then drawSegments(d)
    if not m.chapsDrawn and d > 0 and m.chapters.Count() > 0 then drawChapters(d)
end sub

sub togglePause()
    st = m.video.state
    if st = "paused"
        m.video.control = "resume"
        showChrome()
    else if st = "playing" or st = "buffering"
        m.video.control = "pause"
        showChrome()
    end if
end sub

' Holding left / right skips further each time: 10 s, then 30 s, then a minute. It jumps once you let go.
sub nudge(dir as Integer)
    if m.isLive or not m.started then return
    t = m.clock.TotalMilliseconds()
    if m.seekTarget < 0
        m.seekTarget = m.video.position
        m.seekAcc = 0
    else if t - m.seekSince > 900
        m.seekAcc = 0
    end if
    m.seekSince = t
    m.seekAcc = m.seekAcc + 1
    jump = 10
    if m.seekAcc > 12
        jump = 60
    else if m.seekAcc > 5
        jump = 30
    end if
    d = totalSecs()
    target = m.seekTarget + dir * jump
    if target < 0 then target = 0
    if d > 2 and target > d - 2 then target = d - 2
    m.seekTarget = target
    showChrome()
    showThumb(target)
    m.seekTimer.control = "stop"
    m.seekTimer.control = "start"
end sub

sub onSeekCommit()
    if m.seekTarget < 0 then return
    target = m.seekTarget
    m.seekTarget = -1.0
    m.seekAcc = 0
    m.thumbBox.visible = false
    seekTo(target)
    if m.chrome.visible then restartChromeTimer()
end sub

sub seekTo(seconds as Dynamic)
    if seconds < 0 then seconds = 0
    m.video.seek = seconds
    renderChrome()
end sub

sub cancelSeek()
    m.seekTimer.control = "stop"
    m.seekTarget = -1.0
    m.seekAcc = 0
    m.thumbBox.visible = false
    renderChrome()
end sub

' ---- Options ----

sub openOptions()
    labels = []
    acts = []
    subs = m.video.availableSubtitleTracks
    if subs <> invalid and subs.Count() > 0
        labels.Push("Subtitles")
        acts.Push("subs")
    end if
    auds = m.video.availableAudioTracks
    if (auds <> invalid and auds.Count() > 1) or serverAudios(m.src).Count() > 1
        labels.Push("Sound")
        acts.Push("audio")
    end if
    if not m.isLive
        labels.Push("Quality: " + qualityName(currentQuality()))
        acts.Push("quality")
    end if
    if not m.isLive and m.started
        labels.Push("Play from the beginning")
        acts.Push("begin")
    end if
    if not m.isLive and m.started and m.chapters.Count() > 1
        labels.Push("Chapters")
        acts.Push("chaps")
    end if
    labels.Push(sleepLabel())
    acts.Push("sleep")
    if m.queue <> invalid and m.queueIndex > 0
        labels.Push("Previous: " + titleText(m.queue[m.queueIndex - 1]))
        acts.Push("prev")
    end if
    pe = invalid
    if m.queue = invalid and m.item.Type = "Episode" then pe = previousEpisode()
    if pe <> invalid
        labels.Push("Previous episode: " + episodeLabel(pe))
        acts.Push("prevEp")
    end if
    n = nextItem()
    if n <> invalid
        if n.Type = "Episode" then labels.Push("Next episode: " + episodeLabel(n)) else labels.Push("Next: " + titleText(n))
        acts.Push("next")
    end if
    if m.queue = invalid and m.item.Type = "Episode" and m.item.SeriesId <> invalid
        labels.Push("Episodes")
        acts.Push("eps")
    end if
    if m.src <> invalid
        labels.Push("Stream info")
        acts.Push("info")
    end if
    labels.Push("Send a playback report")
    acts.Push("sendReport")
    labels.Push("Close")
    acts.Push("close")
    showOptionList("Options", labels, acts)
end sub

sub showOptionList(title as String, labels as Object, acts as Object, focusAt = 0 as Integer)
    m.optTitle.text = title
    m.optMode = ""
    m.optSub.visible = false
    m.optList.translation = [1240, 160]
    root = CreateObject("roSGNode", "ContentNode")
    for each l in labels
        c = root.createChild("ContentNode")
        c.title = l
    end for
    m.optActs = acts
    m.optList.content = root
    if focusAt < 0 or focusAt >= labels.Count() then focusAt = 0
    m.optList.jumpToItem = focusAt
    m.options.visible = true
    m.optionsOpen = true
    m.optList.setFocus(true)
end sub

sub closeOptions()
    if not m.optionsOpen then return
    m.optionsOpen = false
    m.optMode = ""
    m.options.visible = false
    if not m.asking then m.top.setFocus(true)
    ' The controls' 5 seconds start once the options are gone.
    if m.chrome.visible then restartChromeTimer()
end sub

sub onOption()
    i = m.optList.itemSelected
    if i < 0 or i >= m.optActs.Count() then return
    a = m.optActs[i]
    m.lastInput = nowSecs()
    m.autoInRow = 0
    if a = "none"
        return
    else if a = "close"
        closeOptions()
    else if a = "subs"
        labels = ["Off"]
        acts = ["sub:off"]
        k = 0
        for each s in m.video.availableSubtitleTracks
            nm = s.Description
            if nm = invalid or nm = "" then nm = s.Language
            if nm = invalid or nm = "" then nm = "Subtitles " + (k + 1).ToStr()
            labels.Push(nm)
            acts.Push("sub:" + k.ToStr())
            k = k + 1
        end for
        showOptionList("Subtitles", labels, acts)
    else if a = "audio" and m.method = "Transcode" and serverAudios(m.src).Count() > 1
        ' A converted stream has only one track, so list the file's tracks; picking one restarts the stream with it.
        labels = []
        acts = []
        cur = currentServerAudio(m.src)
        for each s in serverAudios(m.src)
            nm = s.DisplayTitle
            if nm = invalid or nm = "" then nm = s.Language
            if nm = invalid or nm = "" then nm = "Track " + s.Index.ToStr()
            if s.Index = cur then nm = "✓ " + nm
            labels.Push(nm)
            acts.Push("saud:" + s.Index.ToStr())
        end for
        showOptionList("Sound", labels, acts)
    else if Left(a, 5) = "saud:"
        idx = Mid(a, 6).ToInt()
        closeOptions()
        if idx = currentServerAudio(m.src) then return
        for each s in serverAudios(m.src)
            if s.Index = idx then rememberTrack("aud", { lang: s.Language, name: s.DisplayTitle })
        end for
        changeServerAudio(idx)
    else if a = "audio"
        labels = []
        acts = []
        k = 0
        for each s in m.video.availableAudioTracks
            nm = s.Name
            if nm = invalid or nm = "" then nm = s.Language
            if nm = invalid or nm = "" then nm = "Track " + (k + 1).ToStr()
            labels.Push(nm)
            acts.Push("aud:" + k.ToStr())
            k = k + 1
        end for
        showOptionList("Sound", labels, acts)
    else if a = "quality"
        labels = []
        acts = []
        cur = currentQuality()
        at = 0
        k = 0
        for each q in qualityChoices()
            nm = qualityName(q)
            if q = cur
                nm = "✓ " + nm
                at = k
            end if
            labels.Push(nm)
            acts.Push("q:" + q.ToStr())
            k = k + 1
        end for
        showOptionList("Quality", labels, acts, at)
    else if Left(a, 2) = "q:"
        bps = Mid(a, 3).ToInt()
        closeOptions()
        if bps = currentQuality() then return
        changeQuality(bps)
    else if a = "info"
        labels = streamInfo()
        acts = []
        for each l in labels
            acts.Push("none")
        end for
        labels.Push("Close")
        acts.Push("close")
        showOptionList("Stream info", labels, acts)
    else if a = "sendReport"
        name = m.item.Name
        if name = invalid then name = ""
        lines = []
        if m.src <> invalid then lines.Append(streamInfo())
        lines.Push("")
        lines.Append(m.diary)
        sendReport(name, "Playback report (sent from Options)", lines)
        closeOptions()
        toast("Report sent")
    else if a = "sleep"
        labels = ["Off", "15 minutes", "30 minutes", "45 minutes", "60 minutes", "90 minutes"]
        acts = ["slp:0", "slp:15", "slp:30", "slp:45", "slp:60", "slp:90"]
        if not m.isLive
            if m.item.Type = "Episode" then labels.Push("End of this episode") else labels.Push("End of this video")
            acts.Push("slp:end")
        end if
        showOptionList("Sleep timer", labels, acts)
    else if a = "slp:end"
        m.sleepAt = -1
        m.sleepAtEnd = true
        closeOptions()
        toast("Huefin stops at the end of this one.")
    else if Left(a, 4) = "slp:"
        mins = Mid(a, 5).ToInt()
        m.sleepAtEnd = false
        if mins > 0
            m.sleepAt = nowSecs() + mins * 60
            toast("Sleep timer: " + mins.ToStr() + " minutes.")
        else
            m.sleepAt = -1
            toast("Sleep timer off.")
        end if
        closeOptions()
    else if a = "begin"
        closeOptions()
        seekTo(0)
    else if a = "next"
        closeOptions()
        playNext()
    else if a = "prev"
        closeOptions()
        playPrevious()
    else if a = "prevEp"
        pe = previousEpisode()
        closeOptions()
        if pe <> invalid then switchTo(pe, 0)
    else if a = "eps"
        showEpisodeList()
    else if Left(a, 4) = "sep:"
        k = Mid(a, 5).ToInt()
        if k >= 0 and k < m.epShown.Count()
            ep = m.epShown[k]
            closeOptions()
            playListedEpisode(ep)
        end if
    else if a = "chaps"
        showChapterList()
    else if Left(a, 5) = "chap:"
        k = Mid(a, 6).ToInt()
        closeOptions()
        if k >= 0 and k < m.chapters.Count()
            cancelSeek()
            seekTo(m.chapters[k].start)
            showChrome()
        end if
    else if a = "sub:off"
        m.video.globalCaptionMode = "Off"
        rememberTrack("sub", invalid)
        closeOptions()
    else if Left(a, 4) = "sub:"
        k = Mid(a, 5).ToInt()
        tracks = m.video.availableSubtitleTracks
        if tracks <> invalid and k < tracks.Count()
            m.video.subtitleTrack = tracks[k].TrackName
            m.video.globalCaptionMode = "On"
            rememberTrack("sub", { lang: tracks[k].Language, name: tracks[k].Description })
        end if
        closeOptions()
    else if Left(a, 4) = "aud:"
        k = Mid(a, 5).ToInt()
        tracks = m.video.availableAudioTracks
        if tracks <> invalid and k < tracks.Count()
            m.video.audioTrack = tracks[k].Track
            rememberTrack("aud", { lang: tracks[k].Language, name: tracks[k].Name })
        end if
        closeOptions()
    end if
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
    switchTo(t, 0)
end sub

sub onBannerDone()
    m.banner.visible = false
end sub

' ---- The remote ----

function onKeyEvent(key as String, press as Boolean) as Boolean
    if not press then return false
    if m.closing then return true
    if m.asking
        if key = "back" then answerStill(false)
        return true
    end if
    ' Any key means someone's watching.
    m.lastInput = nowSecs()
    m.autoInRow = 0
    if m.optionsOpen
        ' Episodes: left / right go to the season before or after.
        if m.optMode = "eps" and (key = "left" or key = "right")
            if key = "left" then switchSeason(-1) else switchSeason(1)
        else if key = "back" or key = "left" or key = "options"
            closeOptions()
        end if
        return true
    end if
    if key = "back"
        if m.seekTarget >= 0
            cancelSeek()
            return true
        end if
        if m.upNext.visible
            ' Keep watching the credits; this time the player closes at the end.
            m.upNextHidden = true
            m.upNext.visible = false
            return true
        end if
        stopAndLeave()
        return true
    end if
    if key = "options"
        openOptions()
        return true
    end if
    ' Any other key brings the controls back and starts their 5 seconds again.
    showChrome()
    if m.isLive
        if key = "up" or key = "right"
            changeChannel(1)
        else if key = "down" or key = "left"
            changeChannel(-1)
        else if key = "play"
            togglePause()
        end if
        return true
    end if
    if key = "left" or key = "rewind"
        nudge(-1)
    else if key = "right" or key = "fastforward"
        nudge(1)
    else if key = "replay"
        p = m.video.position - 10
        if p < 0 then p = 0
        seekTo(p)
        showChrome()
    else if key = "OK"
        if m.seekTarget >= 0
            onSeekCommit()
        else if m.upNext.visible
            m.upNext.visible = false
            m.upNextFired = true
            playNext()
        else if m.skipBox.visible
            doSkip()
        else
            togglePause()
        end if
    else if key = "play"
        togglePause()
    else if key = "down"
        openOptions()
    end if
    return true
end function

' ---- Track choices remembered per show (every episode) or per movie ----
' What you pick under Sound or Subtitles is used again next time for the same show or movie; the general defaults
' in Settings don't change (one foreign film or anime doesn't switch everything else).

function trackMemoryKey() as String
    id = m.item.SeriesId
    if id = invalid or id = "" then id = m.item.Id
    return "trk_" + id
end function

sub rememberTrack(kind as String, t as Dynamic)
    if m.item = invalid then return
    saved = ParseJson(regRead(trackMemoryKey(), "{}"))
    if saved = invalid then saved = {}
    if t = invalid then saved[kind] = { off: true } else saved[kind] = { lang: strOrEmpty(t.lang), name: strOrEmpty(t.name) }
    regWrite(trackMemoryKey(), FormatJson(saved))
end sub

function strOrEmpty(v as Dynamic) as String
    if v = invalid then return ""
    return v
end function

' Called once the video is playing (Roku only lists its tracks by then).
sub applyRememberedTracks()
    if m.item = invalid or m.isLive then return
    saved = ParseJson(regRead(trackMemoryKey(), ""))
    if saved = invalid then saved = {}
    a = saved.aud
    tracks = m.video.availableAudioTracks
    if a <> invalid
        k = matchTrack(tracks, a, "Name")
        if k >= 0 then m.video.audioTrack = tracks[k].Track
    else if tracks <> invalid and tracks.Count() > 1
        ' Nothing picked for this show yet: if the file starts on a track in another language, use the Roku's language.
        dev = deviceLang()
        curLang = ""
        for each t in tracks
            if t.Track = m.video.audioTrack then curLang = langKey(t.Language)
        end for
        if dev <> "" and curLang <> dev
            for each t in tracks
                if langKey(t.Language) = dev
                    m.video.audioTrack = t.Track
                    exit for
                end if
            end for
        end if
    end if
    s = saved.sub
    if s <> invalid
        if s.off = true
            m.video.globalCaptionMode = "Off"
        else
            k = matchTrack(m.video.availableSubtitleTracks, s, "Description")
            if k >= 0
                m.video.subtitleTrack = m.video.availableSubtitleTracks[k].TrackName
                m.video.globalCaptionMode = "On"
            end if
        end if
    end if
end sub

' ---- Sound tracks the server knows about (used when it converts, since the stream then has just one) ----

function serverAudios(src as Dynamic) as Object
    out = []
    if src = invalid or src.MediaStreams = invalid then return out
    for each s in src.MediaStreams
        if s.Type = "Audio" and s.Index <> invalid then out.Push(s)
    end for
    return out
end function

' The file track the server is sending (or would send).
function currentServerAudio(src as Dynamic) as Integer
    if m.audioIndex <> invalid then return m.audioIndex
    if src <> invalid and src.DefaultAudioStreamIndex <> invalid then return src.DefaultAudioStreamIndex
    auds = serverAudios(src)
    for each s in auds
        if s.IsDefault = true then return s.Index
    end for
    if auds.Count() > 0 then return auds[0].Index
    return -1
end function

' The track to ask for: the one picked before for this show or movie, else one in the Roku's language when the
' file's default is in another language. -1 means keep the server's choice.
function preferredServerAudio(src as Object) as Integer
    auds = serverAudios(src)
    if auds.Count() < 2 then return -1
    saved = ParseJson(regRead(trackMemoryKey(), ""))
    if saved <> invalid and saved.aud <> invalid and saved.aud.off <> true
        want = saved.aud
        for each s in auds
            if want.name <> invalid and want.name <> "" and s.DisplayTitle = want.name then return s.Index
        end for
        for each s in auds
            if want.lang <> invalid and want.lang <> "" and langKey(s.Language) = langKey(want.lang) then return s.Index
        end for
    end if
    dev = deviceLang()
    if dev = "" then return -1
    cur = currentServerAudio(src)
    for each s in auds
        if s.Index = cur and langKey(s.Language) = dev then return -1
    end for
    for each s in auds
        if langKey(s.Language) = dev then return s.Index
    end for
    return -1
end function

' Restart this title where it is, with another sound track from the server.
sub changeServerAudio(idx as Integer)
    ticks = m.startTicks
    if m.started and m.video.position > 1 then ticks = Int(m.video.position) * 10000000&
    toast("Switching the sound…")
    m.keepAudio = idx
    switchTo(m.item, ticks)
end sub

' ---- Options → Quality and Stream info ----

' The same choices as the other Huefin apps (bits per second; the first is Settings' Maximum).
function qualityChoices() as Object
    return [120000000, 40000000, 20000000, 10000000, 8000000, 4000000, 2000000]
end function

function qualityName(bps as Integer) as String
    if bps >= 120000000 then return "Maximum (original file)"
    return mbps(bps)
end function

' The quality in effect: the one picked in the player, else the one in Settings.
function currentQuality() as Integer
    if m.sessionBitrate <> invalid then return m.sessionBitrate
    return regRead("bitrate", "120000000").ToInt()
end function

' e.g. 20000000 -> "20 Mbps", 12345678 -> "12.3 Mbps".
function mbps(bps as Dynamic) as String
    t = Int(bps / 100000 + 0.5)
    whole = Int(t / 10)
    frac = t - whole * 10
    out = whole.ToStr()
    if frac > 0 then out = out + "." + frac.ToStr()
    return out + " Mbps"
end function

' Restart this title where it is with another streaming quality; it stays for the rest of this player session.
sub changeQuality(bps as Integer)
    ticks = m.startTicks
    if m.started and m.video.position > 1 then ticks = Int(m.video.position) * 10000000&
    toast("Changing the quality…")
    note("quality picked in Options: " + bps.ToStr())
    m.sessionBitrate = bps
    ' Keep the sound track the server is sending.
    m.keepAudio = m.audioIndex
    switchTo(m.item, ticks)
end sub

' A stream's codec in lower case, e.g. "hevc".
function streamText(s as Object) as String
    out = ""
    if s.Codec <> invalid then out = LCase(s.Codec)
    return out
end function

' How this title is playing, one short line each (Options → Stream info, and playback reports).
function streamInfo() as Object
    out = []
    src = m.src
    if src = invalid then return out
    if m.method = "DirectPlay"
        out.Push("Direct play (the original file)")
    else
        out.Push("Server converting")
    end if
    if src.Container <> invalid then out.Push("Container: " + LCase(src.Container))
    vid = invalid
    aud = invalid
    want = currentServerAudio(src)
    if src.MediaStreams <> invalid
        for each s in src.MediaStreams
            if s.Type = "Video" and vid = invalid then vid = s
            if s.Type = "Audio" and s.Index = want then aud = s
        end for
    end if
    if vid <> invalid
        v = "Video: " + streamText(vid)
        if vid.Width <> invalid and vid.Height <> invalid then v = v + " · " + vid.Width.ToStr() + "×" + vid.Height.ToStr()
        hdr = vid.VideoRangeType
        if hdr = invalid then hdr = vid.VideoRange
        if hdr <> invalid and hdr <> "" then v = v + " · " + hdr
        out.Push(v)
    end if
    if aud <> invalid
        a = "Sound: " + streamText(aud)
        if aud.Language <> invalid and aud.Language <> "" then a = a + " · " + aud.Language
        if aud.ChannelLayout <> invalid and aud.ChannelLayout <> ""
            a = a + " · " + aud.ChannelLayout
        else if aud.Channels <> invalid
            a = a + " · " + aud.Channels.ToStr() + " ch"
        end if
        out.Push(a)
    end if
    if m.method <> "DirectPlay" and src.TranscodingUrl <> invalid
        u = src.TranscodingUrl
        vc = CreateObject("roRegex", "[?&]VideoCodec=([^&]+)", "i").Match(u)
        ac = CreateObject("roRegex", "[?&]AudioCodec=([^&]+)", "i").Match(u)
        conv = ""
        if vc.Count() > 1 then conv = "video " + vc[1]
        if ac.Count() > 1
            if conv <> "" then conv = conv + ", "
            conv = conv + "sound " + ac[1]
        end if
        if conv <> "" then out.Push("Converting to: " + conv)
    end if
    if src.Bitrate <> invalid then out.Push("File bitrate: " + mbps(src.Bitrate))
    out.Push("Quality limit: " + qualityName(requestBitrate()))
    reasons = src.TranscodeReasons
    if reasons <> invalid and GetInterface(reasons, "ifArray") <> invalid
        for each r in reasons
            out.Push("Why: " + r)
        end for
    else if reasons <> invalid and GetInterface(reasons, "ifString") <> invalid and reasons <> ""
        out.Push("Why: " + reasons)
    end if
    return out
end function

' The Roku's language (from its locale, e.g. en_US), in the same form as langKey.
function deviceLang() as String
    return langKey(CreateObject("roDeviceInfo").GetCurrentLocale())
end function

' Language codes compared in one form: "en", "eng", "en-US" and "en_US" all give "eng".
function langKey(code as Dynamic) as String
    if code = invalid then return ""
    c = LCase(code)
    if c = "" or c = "und" then return ""
    c = c.Split("_")[0]
    c = c.Split("-")[0]
    two = { en: "eng", es: "spa", fr: "fre", de: "ger", it: "ita", pt: "por", ru: "rus", uk: "ukr", ja: "jpn", zh: "chi", ko: "kor", nl: "dut", pl: "pol", sv: "swe", ar: "ara", hi: "hin", he: "heb", tr: "tur" }
    alt = { fra: "fre", deu: "ger", zho: "chi", nld: "dut" }
    if two.DoesExist(c) then return two[c]
    if alt.DoesExist(c) then return alt[c]
    return c
end function

' Same name first, then the same language.
function matchTrack(tracks as Dynamic, want as Object, nameField as String) as Integer
    if tracks = invalid then return -1
    for k = 0 to tracks.Count() - 1
        if want.name <> "" and tracks[k][nameField] = want.name then return k
    end for
    for k = 0 to tracks.Count() - 1
        if want.lang <> "" and tracks[k].Language = want.lang then return k
    end for
    return -1
end function
