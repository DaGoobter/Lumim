sub init()
    m.backdrop = m.top.findNode("backdrop")
    m.titleLabel = m.top.findNode("title")
    m.meta = m.top.findNode("meta")
    m.overview = m.top.findNode("overview")
    m.buttons = m.top.findNode("buttons")
    m.episodes = m.top.findNode("episodes")
    m.buttons.observeField("buttonSelected", "onButton")
    m.episodes.observeField("rowItemSelected", "onEpisode")
    m.top.observeField("visible", "onVisible")
    m.actions = []
    m.versionIndex = 0
end sub

' "4K · 58.2 GB": a version's name on the server, else its resolution, and its size.
function versionLabel(src as Object) as String
    parts = []
    if src.Name <> invalid and src.Name <> "" then parts.Push(src.Name)
    if parts.Count() = 0 and src.MediaStreams <> invalid
        for each s in src.MediaStreams
            if s.Type = "Video" and s.Height <> invalid
                if s.Height >= 2000
                    parts.Push("4K")
                else if s.Height >= 1000
                    parts.Push("1080p")
                else
                    parts.Push(s.Height.ToStr() + "p")
                end if
                exit for
            end if
        end for
    end if
    if src.Size <> invalid and src.Size > 0 then parts.Push(Left(Str(src.Size / 1073741824#).Trim(), 4) + " GB")
    if parts.Count() = 0 then return "Version"
    return parts.Join(" · ")
end function

' The version Play uses (4K, 1080p, ...), when the server has more than one.
function chosenVersion(it as Object) as Dynamic
    if it.MediaSources = invalid or it.MediaSources.Count() < 2 then return invalid
    if m.versionIndex >= it.MediaSources.Count() then m.versionIndex = 0
    return it.MediaSources[m.versionIndex]
end function

sub onParams()
    m.item = m.top.params.item
    show(m.item)
    reload()
end sub

sub onVisible()
    ' Back from playing: the resume point and next episode change. Wait a moment so the player's "stopped here"
    ' reaches the server first, or the page (and Resume) would show the old spot.
    if m.top.visible and m.item <> invalid
        if m.backTimer = invalid
            m.backTimer = CreateObject("roSGNode", "Timer")
            m.backTimer.duration = 1.5
            m.backTimer.repeat = false
            m.backTimer.observeField("fire", "reload")
        end if
        m.backTimer.control = "start"
    end if
end sub

sub reload()
    jfGet("Users/" + m.global.userId + "/Items/" + m.item.Id, invalid, "item", "onItem")
end sub

sub onTakeFocus()
    m.buttons.setFocus(true)
end sub

sub onItem(e as Object)
    r = e.getData()
    if r.code = 200 and r.json <> invalid
        m.item = r.json
        show(m.item)
    end if
end sub

sub show(it as Object)
    t = it.Name
    if t = invalid then t = ""
    if it.Type = "Episode" and it.SeriesName <> invalid then t = it.SeriesName + ": " + t
    m.titleLabel.text = t
    bits = []
    if it.Type = "Episode" then bits.Push(episodeLabel(it))
    if it.ProductionYear <> invalid then bits.Push(it.ProductionYear.ToStr())
    if it.OfficialRating <> invalid then bits.Push(it.OfficialRating)
    if it.RunTimeTicks <> invalid and it.RunTimeTicks > 0 then bits.Push((Int(it.RunTimeTicks / 600000000)).ToStr() + " min")
    if it.CommunityRating <> invalid then bits.Push("★ " + Left(Str(it.CommunityRating).Trim(), 3))
    if it.Genres <> invalid and it.Genres.Count() > 0 then bits.Push(it.Genres[0])
    m.meta.text = bits.Join("   ·   ")
    ov = it.Overview
    if ov = invalid then ov = ""
    m.overview.text = ov
    bd = ""
    if it.BackdropImageTags <> invalid and it.BackdropImageTags.Count() > 0
        bd = imageUrl(it.Id, "Backdrop", 1920)
    else if it.ParentBackdropItemId <> invalid
        bd = imageUrl(it.ParentBackdropItemId, "Backdrop", 1920)
    end if
    m.backdrop.uri = bd
    if it.Type = "Series"
        jfGet("Shows/NextUp", { userId: m.global.userId, seriesId: it.Id, limit: 1 }, "next", "onNextUp")
        if m.episodes.content = invalid then jfGet("Shows/" + it.Id + "/Episodes", { userId: m.global.userId, fields: "Overview,PrimaryImageAspectRatio" }, "eps", "onEpisodes")
    else
        setPlayButtons(it)
    end if
end sub

' New buttons replace the ones on screen. If the remote was on them it stays on them: the old highlighted button may be
' gone (fewer buttons after finishing an episode).
sub setButtons(labels as Object)
    had = m.buttons.isInFocusChain()
    at = m.buttons.buttonFocused
    m.buttons.buttons = labels
    if not had then return
    m.buttons.setFocus(true)
    if at >= labels.Count() then m.buttons.focusButton = 0
end sub

sub setPlayButtons(it as Object)
    labels = []
    m.actions = []
    ticks = 0
    if it.UserData <> invalid and it.UserData.PlaybackPositionTicks <> invalid then ticks = it.UserData.PlaybackPositionTicks
    v = chosenVersion(it)
    sid = invalid
    if v <> invalid then sid = v.Id
    if ticks > 600000000
        labels.Push("Resume from " + formatTime(Int(ticks / 10000000)))
        m.actions.Push({ play: it, ticks: ticks, source: sid })
        labels.Push("Play from the beginning")
        m.actions.Push({ play: it, ticks: 0, source: sid })
    else
        labels.Push("Play")
        m.actions.Push({ play: it, ticks: 0, source: sid })
    end if
    ' OK on this button switches to the next version; Play then uses it.
    if v <> invalid
        labels.Push("Version: " + versionLabel(v))
        m.actions.Push({ version: true })
    end if
    played = it.UserData <> invalid and it.UserData.Played = true
    if played then labels.Push("Mark unwatched") else labels.Push("Mark watched")
    m.actions.Push({ watched: not played })
    setButtons(labels)
end sub

sub onNextUp(e as Object)
    r = e.getData()
    labels = []
    m.actions = []
    if r.code = 200 and r.json <> invalid and r.json.Items.Count() > 0
        ep = r.json.Items[0]
        ticks = 0
        if ep.UserData <> invalid and ep.UserData.PlaybackPositionTicks <> invalid then ticks = ep.UserData.PlaybackPositionTicks
        verb = "Play "
        if ticks > 600000000 then verb = "Resume "
        labels.Push(verb + episodeLabel(ep))
        m.actions.Push({ play: ep, ticks: ticks })
    end if
    played = m.item.UserData <> invalid and m.item.UserData.Played = true
    if played then labels.Push("Mark unwatched") else labels.Push("Mark watched")
    m.actions.Push({ watched: not played })
    setButtons(labels)
end sub

sub onEpisodes(e as Object)
    r = e.getData()
    if r.code <> 200 or r.json = invalid then return
    root = CreateObject("roSGNode", "ContentNode")
    rows = {}
    order = []
    for each ep in r.json.Items
        sn = "Specials"
        if ep.ParentIndexNumber <> invalid and ep.ParentIndexNumber > 0 then sn = "Season " + ep.ParentIndexNumber.ToStr()
        if rows[sn] = invalid
            rows[sn] = root.createChild("ContentNode")
            rows[sn].title = sn
            order.Push(sn)
        end if
        n = makeItemNode(ep, true)
        t = ep.Name
        if t = invalid then t = ""
        n.title = episodeLabel(ep) + "  " + t
        n.HDPosterUrl = imageUrl(ep.Id, "Primary", 500)
        rows[sn].appendChild(n)
    end for
    sizes = []
    for i = 1 to root.getChildCount()
        sizes.Push([340, 253])
    end for
    m.episodes.rowItemSize = sizes
    m.episodes.content = root
    m.episodes.visible = root.getChildCount() > 0
end sub

sub onButton()
    a = m.actions[m.buttons.buttonSelected]
    if a = invalid then return
    if a.version <> invalid
        m.versionIndex = m.versionIndex + 1
        sel = m.buttons.buttonSelected
        setPlayButtons(m.item)
        m.buttons.focusButton = sel
    else if a.play <> invalid
        m.top.action = { kind: "play", item: a.play, startTicks: a.ticks, mediaSourceId: a.source }
    else if a.watched <> invalid
        path = "Users/" + m.global.userId + "/PlayedItems/" + m.item.Id
        if a.watched
            jfPost(path, invalid, invalid, "w", "onMarked")
        else
            startRequest(jfUrl(path), "DELETE", jfHeaders(), "{}", "w", "onMarked")
        end if
    end if
end sub

sub onMarked(e as Object)
    reload()
end sub

sub onEpisode()
    s = m.episodes.rowItemSelected
    ep = m.episodes.content.getChild(s[0]).getChild(s[1]).item
    ticks = 0
    if ep.UserData <> invalid and ep.UserData.PlaybackPositionTicks <> invalid then ticks = ep.UserData.PlaybackPositionTicks
    m.top.action = { kind: "play", item: ep, startTicks: ticks }
end sub

function onKeyEvent(key as String, press as Boolean) as Boolean
    if not press then return false
    if key = "down" and m.buttons.isInFocusChain() and m.episodes.visible
        m.episodes.setFocus(true)
        return true
    else if key = "up" and m.episodes.isInFocusChain()
        m.buttons.setFocus(true)
        return true
    end if
    return false
end function
