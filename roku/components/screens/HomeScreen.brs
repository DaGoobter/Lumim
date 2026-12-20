' Home: Continue Watching, Next Up, then what's new in each library.
sub init()
    m.rows = m.top.findNode("rows")
    m.status = m.top.findNode("status")
    m.rows.observeField("rowItemSelected", "onSelected")
    m.top.observeField("visible", "onVisible")
    m.loadedAt = 0
    load()
end sub

sub onParams()
end sub

sub onTakeFocus()
    if m.rows.content <> invalid and m.rows.content.getChildCount() > 0 then m.rows.setFocus(true) else m.top.setFocus(true)
end sub

sub onVisible()
    ' Back from a movie: refresh so Continue Watching is up to date.
    if m.top.visible then load()
end sub

sub load()
    uid = m.global.userId
    m.parts = { resume: invalid, nextup: invalid, views: invalid }
    m.latest = {}
    m.pendingLatest = 0
    fields = "PrimaryImageAspectRatio,Overview,ParentThumbItemId,SeriesPrimaryImageTag"
    jfGet("Users/" + uid + "/Items/Resume", { limit: 12, fields: fields, mediaTypes: "Video", enableImageTypes: "Primary,Backdrop,Thumb" }, "resume", "onPart")
    jfGet("Shows/NextUp", { userId: uid, limit: 12, fields: fields, enableImageTypes: "Primary,Backdrop,Thumb" }, "nextup", "onPart")
    jfGet("Users/" + uid + "/Views", invalid, "views", "onPart")
end sub

sub onPart(e as Object)
    r = e.getData()
    if r.code <> 200 or r.json = invalid
        if r.tag = "views" then m.status.text = "Couldn't reach your server. Check that it's on, then come back to Home."
        m.parts[r.tag] = []
        maybeBuild()
        return
    end if
    if r.tag = "views"
        m.parts.views = r.json.Items
        for each v in r.json.Items
            ct = v.CollectionType
            if ct = "movies" or ct = "tvshows"
                m.pendingLatest = m.pendingLatest + 1
                jfGet("Users/" + m.global.userId + "/Items/Latest", { parentId: v.Id, limit: 16, fields: "PrimaryImageAspectRatio,Overview" }, "latest:" + v.Id, "onLatest")
            end if
        end for
    else
        m.parts[r.tag] = r.json.Items
    end if
    maybeBuild()
end sub

sub onLatest(e as Object)
    r = e.getData()
    id = Mid(r.tag, 8)
    if r.code = 200 and r.json <> invalid then m.latest[id] = r.json else m.latest[id] = []
    m.pendingLatest = m.pendingLatest - 1
    maybeBuild()
end sub

sub maybeBuild()
    if m.parts.resume = invalid or m.parts.nextup = invalid or m.parts.views = invalid or m.pendingLatest > 0 then return
    root = CreateObject("roSGNode", "ContentNode")
    sizes = []
    heights = []
    addRow(root, sizes, heights, "Continue Watching", m.parts.resume, true)
    addRow(root, sizes, heights, "Next Up", m.parts.nextup, true)
    for each v in m.parts.views
        list = m.latest[v.Id]
        if list <> invalid then addRow(root, sizes, heights, "New in " + v.Name, list, false)
    end for
    if root.getChildCount() = 0
        m.status.text = "Nothing here yet. Add some movies or shows to your server."
        m.status.visible = true
        return
    end if
    m.status.visible = false
    hadFocus = m.rows.isInFocusChain()
    m.rows.rowItemSize = sizes
    m.rows.rowHeights = heights
    m.rows.numRows = 3
    m.rows.content = root
    if hadFocus or m.top.hasFocus() then m.rows.setFocus(true)
    m.loadedAt = 1
end sub

sub addRow(root as Object, sizes as Object, heights as Object, title as String, items as Object, wide as Boolean)
    if items = invalid or items.Count() = 0 then return
    row = root.createChild("ContentNode")
    row.title = title
    for each it in items
        row.appendChild(makeItemNode(it, wide))
    end for
    if wide
        sizes.Push([340, 253])
        heights.Push(326)
    else
        sizes.Push([200, 362])
        heights.Push(436)
    end if
end sub

sub onSelected()
    s = m.rows.rowItemSelected
    row = m.rows.content.getChild(s[0])
    n = row.getChild(s[1])
    item = n.item
    ' Continue Watching and Next Up play straight away; everything else opens its page.
    if s[0] < 2 and (row.title = "Continue Watching" or row.title = "Next Up")
        ticks = 0
        if item.UserData <> invalid and item.UserData.PlaybackPositionTicks <> invalid then ticks = item.UserData.PlaybackPositionTicks
        m.top.action = { kind: "play", item: item, startTicks: ticks }
    else
        m.top.action = { kind: "open", item: item }
    end if
end sub
