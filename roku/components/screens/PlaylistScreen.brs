' A playlist: everything in it, in order; Play, Shuffle, or OK on an entry to start there.
sub init()
    m.titleLabel = m.top.findNode("title")
    m.count = m.top.findNode("count")
    m.buttons = m.top.findNode("buttons")
    m.list = m.top.findNode("list")
    m.buttons.observeField("buttonSelected", "onButton")
    m.list.observeField("itemSelected", "onEntry")
    m.items = []
end sub

sub onParams()
    m.playlist = m.top.params.item
    name = m.playlist.Name
    if name = invalid then name = ""
    m.titleLabel.text = name
    if m.playlist.Type = "MusicAlbum"
        ' An album: its songs in disc and track order.
        artist = m.playlist.AlbumArtist
        if artist <> invalid and artist <> "" then m.titleLabel.text = name + "   ·   " + artist
        jfGet("Items", { userId: m.global.userId, parentId: m.playlist.Id, includeItemTypes: "Audio", recursive: true, sortBy: "ParentIndexNumber,IndexNumber,SortName", fields: "PrimaryImageAspectRatio" }, "items", "onItems")
    else
        jfGet("Playlists/" + m.playlist.Id + "/Items", { userId: m.global.userId, fields: "PrimaryImageAspectRatio,Overview" }, "items", "onItems")
    end if
end sub

sub onTakeFocus()
    if m.items.Count() > 0 then m.buttons.setFocus(true) else m.top.setFocus(true)
end sub

' What Huefin for Roku plays from a playlist: films, episodes, videos and music.
function playable(it as Object) as Boolean
    return it.MediaType = "Video" or it.MediaType = "Audio"
end function

sub onItems(e as Object)
    r = e.getData()
    if r.code <> 200 or r.json = invalid or r.json.Items = invalid
        m.count.text = "Couldn't load this playlist (" + r.code.ToStr() + ")."
        return
    end if
    m.items = []
    for each it in r.json.Items
        if playable(it) then m.items.Push(it)
    end for
    n = m.items.Count()
    total = 0
    root = CreateObject("roSGNode", "ContentNode")
    k = 1
    for each it in m.items
        c = root.createChild("ContentNode")
        c.title = k.ToStr() + ".   " + entryText(it)
        if it.RunTimeTicks <> invalid then total = total + Int(it.RunTimeTicks / 10000000)
        k = k + 1
    end for
    m.list.content = root
    if n = 0
        m.count.text = "Nothing in this playlist that a Roku can play."
        return
    end if
    t = n.ToStr() + " items"
    if n = 1 then t = "1 item"
    if total > 0 then t = t + "   ·   " + formatTime(total)
    m.count.text = t
    m.buttons.buttons = ["Play", "Shuffle"]
    if m.top.hasFocus() then m.buttons.setFocus(true)
end sub

function entryText(it as Object) as String
    name = it.Name
    if name = invalid then name = ""
    if it.Type = "Episode"
        s = ""
        if it.SeriesName <> invalid then s = it.SeriesName + "  "
        return s + episodeLabel(it) + "  " + name
    end if
    if it.Type = "Audio"
        artist = ""
        if m.playlist.Type = "MusicAlbum"
            if it.RunTimeTicks <> invalid then return name + "   ·   " + formatTime(Int(it.RunTimeTicks / 10000000))
            return name
        end if
        if it.AlbumArtist <> invalid
            artist = it.AlbumArtist
        else if it.Artists <> invalid and it.Artists.Count() > 0
            artist = it.Artists[0]
        end if
        if artist <> "" then return name + "   ·   " + artist
        return name
    end if
    if it.ProductionYear <> invalid then return name + "   (" + it.ProductionYear.ToStr() + ")"
    return name
end function

sub onButton()
    if m.items.Count() = 0 then return
    if m.buttons.buttonSelected = 0
        startAt(m.items, 0)
    else
        ' Shuffle: a mixed-up copy, played in that order.
        q = []
        q.Append(m.items)
        for i = q.Count() - 1 to 1 step -1
            j = Rnd(i + 1) - 1
            tmp = q[i]
            q[i] = q[j]
            q[j] = tmp
        end for
        startAt(q, 0)
    end if
end sub

sub onEntry()
    i = m.list.itemSelected
    if i >= 0 and i < m.items.Count() then startAt(m.items, i)
end sub

sub startAt(queue as Object, index as Integer)
    m.top.action = { kind: "play", queue: queue, index: index }
end sub

function onKeyEvent(key as String, press as Boolean) as Boolean
    if not press then return false
    if key = "down" and m.buttons.isInFocusChain() and m.items.Count() > 0
        m.list.setFocus(true)
        return true
    else if key = "up" and m.list.isInFocusChain()
        m.buttons.setFocus(true)
        return true
    end if
    return false
end function
