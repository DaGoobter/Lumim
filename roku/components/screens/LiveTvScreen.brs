' Live TV: every channel with what's on now. OK plays it.
sub init()
    m.grid = m.top.findNode("grid")
    m.status = m.top.findNode("status")
    m.grid.observeField("itemSelected", "onSelected")
    m.top.findNode("refresh").observeField("fire", "load")
    m.top.findNode("refresh").control = "start"
    m.top.observeField("visible", "onVisible")
    load()
end sub

sub onVisible()
    if m.top.visible then load()
end sub

sub onTakeFocus()
    if m.grid.content <> invalid and m.grid.content.getChildCount() > 0 then m.grid.setFocus(true) else m.top.setFocus(true)
end sub

sub load()
    jfGet("LiveTv/Channels", { userId: m.global.userId, addCurrentProgram: true, enableImageTypes: "Primary", limit: 1000 }, "ch", "onChannels")
end sub

sub onChannels(e as Object)
    r = e.getData()
    if r.code <> 200 or r.json = invalid
        m.status.text = "Couldn't load the channels."
        return
    end if
    if r.json.Items.Count() = 0
        m.status.text = "No channels. Live TV is set up on the server, under Dashboard → Live TV."
        return
    end if
    m.status.visible = false
    focused = m.grid.itemFocused
    root = CreateObject("roSGNode", "ContentNode")
    for each ch in r.json.Items
        n = makeItemNode(ch, false)
        t = ""
        if ch.ChannelNumber <> invalid then t = ch.ChannelNumber + "  "
        n.title = t + ch.Name
        n.HDPosterUrl = ""
        if ch.ImageTags <> invalid and ch.ImageTags.Primary <> invalid then n.HDPosterUrl = imageUrl(ch.Id, "Primary", 300)
        n.addFields({ fit: true })
        root.appendChild(n)
    end for
    hadFocus = m.grid.hasFocus() or m.top.hasFocus()
    m.grid.content = root
    if focused > 0 and focused < root.getChildCount() then m.grid.jumpToItem = focused
    if hadFocus then m.grid.setFocus(true)
end sub

sub onSelected()
    m.top.action = { kind: "play", item: m.grid.content.getChild(m.grid.itemSelected).item, startTicks: 0 }
end sub
