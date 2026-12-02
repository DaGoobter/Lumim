' Search with the on-screen keyboard; results on the right.
sub init()
    m.kb = m.top.findNode("kb")
    m.grid = m.top.findNode("grid")
    m.hint = m.top.findNode("hint")
    m.wait = m.top.findNode("wait")
    m.kb.observeField("text", "onText")
    m.wait.observeField("fire", "search")
    m.grid.observeField("itemSelected", "onSelected")
    m.run = 0
end sub

sub onTakeFocus()
    m.kb.setFocus(true)
end sub

sub onText()
    m.wait.control = "stop"
    m.wait.control = "start"
end sub

sub search()
    term = m.kb.text.Trim()
    m.run = m.run + 1
    if Len(term) < 2
        m.grid.content = invalid
        m.hint.visible = true
        return
    end if
    jfGet("Items", { userId: m.global.userId, searchTerm: term, recursive: true, limit: 40, includeItemTypes: "Movie,Series,Episode,TvChannel,BoxSet",
                     fields: "PrimaryImageAspectRatio", enableImageTypes: "Primary,Thumb" }, m.run.ToStr(), "onResults")
end sub

sub onResults(e as Object)
    r = e.getData()
    if r.tag <> m.run.ToStr() or r.code <> 200 or r.json = invalid then return
    root = CreateObject("roSGNode", "ContentNode")
    for each it in r.json.Items
        root.appendChild(makeItemNode(it, false))
    end for
    m.grid.content = root
    m.hint.visible = root.getChildCount() = 0
    if root.getChildCount() = 0 then m.hint.text = "Nothing found for “" + m.kb.text.Trim() + "”."
end sub

sub onSelected()
    m.top.action = { kind: "open", item: m.grid.content.getChild(m.grid.itemSelected).item }
end sub

function onKeyEvent(key as String, press as Boolean) as Boolean
    if not press then return false
    if key = "right" and m.kb.isInFocusChain() and m.grid.content <> invalid and m.grid.content.getChildCount() > 0
        m.grid.setFocus(true)
        return true
    else if key = "left" and m.grid.hasFocus()
        m.kb.setFocus(true)
        return true
    end if
    return false
end function
