' A grid of posters for a library, a folder or a collection. Loads more as you scroll.
sub init()
    m.grid = m.top.findNode("grid")
    m.titleLabel = m.top.findNode("title")
    m.count = m.top.findNode("count")
    m.empty = m.top.findNode("empty")
    m.grid.observeField("itemSelected", "onSelected")
    m.grid.observeField("itemFocused", "onFocused")
    m.total = -1
    m.loading = false
    m.root = CreateObject("roSGNode", "ContentNode")
end sub

sub onParams()
    p = m.top.params
    m.titleLabel.text = p.title
    m.query = p.query
    more()
end sub

sub onTakeFocus()
    if m.root.getChildCount() > 0 then m.grid.setFocus(true) else m.top.setFocus(true)
end sub

sub more()
    if m.loading then return
    have = m.root.getChildCount()
    if m.total >= 0 and have >= m.total then return
    m.loading = true
    q = {}
    q.Append(m.query)
    q.userId = m.global.userId
    q.startIndex = have
    q.limit = 120
    q.fields = "PrimaryImageAspectRatio,Overview"
    q.enableImageTypes = "Primary,Backdrop,Thumb"
    if q.sortBy = invalid then q.sortBy = "SortName"
    jfGet("Items", q, "items", "onItems")
end sub

sub onItems(e as Object)
    r = e.getData()
    m.loading = false
    if r.code <> 200 or r.json = invalid then return
    m.total = r.json.TotalRecordCount
    if m.total = invalid then m.total = 0
    first = m.root.getChildCount() = 0
    for each it in r.json.Items
        m.root.appendChild(makeItemNode(it, false))
    end for
    if m.total = 1 then m.count.text = "1 title" else m.count.text = m.total.ToStr() + " titles"
    if first
        m.grid.content = m.root
        m.empty.visible = m.total = 0
        if m.total > 0 and m.top.hasFocus() then m.grid.setFocus(true)
    end if
end sub

sub onFocused()
    if m.grid.itemFocused > m.root.getChildCount() - 24 then more()
end sub

sub onSelected()
    m.top.action = { kind: "open", item: m.root.getChild(m.grid.itemSelected).item }
end sub
