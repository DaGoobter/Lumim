sub init()
    m.frame = m.top.findNode("frame")
    m.art = m.top.findNode("art")
    m.title = m.top.findNode("title")
    m.sub = m.top.findNode("sub")
    m.bar = m.top.findNode("bar")
    m.barBg = m.top.findNode("barBg")
    m.fallback = m.top.findNode("fallback")
    m.art.observeField("loadStatus", "onArt")
end sub

' The name stands in for the picture only until (or unless) the picture loads.
sub onArt()
    m.fallback.visible = m.art.loadStatus <> "ready"
end sub

sub onSize()
    w = m.top.width
    h = m.top.height
    if w <= 0 or h <= 0 then return
    artH = h - 62
    m.frame.width = w
    m.frame.height = artH
    m.art.width = w
    m.art.height = artH
    ' Decode the picture at the size it's shown, so the Roku shrinks it smoothly instead of skipping pixels.
    m.art.loadWidth = w
    m.art.loadHeight = artH
    m.fallback.width = w - 20
    m.fallback.height = artH
    m.fallback.translation = [10, 0]
    m.barBg.width = w - 24
    m.barBg.height = 6
    m.barBg.translation = [12, artH - 16]
    m.bar.height = 6
    m.bar.translation = [12, artH - 16]
    m.title.width = w
    m.title.translation = [0, artH + 8]
    m.sub.width = w
    m.sub.translation = [0, artH + 36]
    onContent()
end sub

sub onContent()
    c = m.top.itemContent
    if c = invalid then return
    if c.hasField("fit") and c.fit = true then m.art.loadDisplayMode = "scaleToFit" else m.art.loadDisplayMode = "scaleToZoom"
    m.fallback.visible = true
    m.art.uri = c.HDPosterUrl
    m.title.text = c.title
    m.sub.text = c.ShortDescriptionLine1
    m.fallback.text = c.title
    p = 0.0
    if c.hasField("progress") then p = c.progress
    show = p > 0.01 and p < 0.98
    m.bar.visible = show
    m.barBg.visible = show
    if show then m.bar.width = (m.top.width - 24) * p
end sub

sub onFocus()
    f = m.top.focusPercent
    if f > 0.5 then m.title.color = "#FFFFFF" else m.title.color = "#D9D6EE"
end sub
