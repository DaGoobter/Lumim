' Your libraries as big wide cards; OK opens one.
sub init()
    m.grid = m.top.findNode("grid")
    m.grid.observeField("itemSelected", "onSelected")
    jfGet("Users/" + m.global.userId + "/Views", invalid, "views", "onViews")
end sub

sub onParams()
end sub

sub onTakeFocus()
    if m.grid.content <> invalid then m.grid.setFocus(true) else m.top.setFocus(true)
end sub

sub onViews(e as Object)
    r = e.getData()
    if r.code <> 200 or r.json = invalid then return
    root = CreateObject("roSGNode", "ContentNode")
    hasPlaylists = false
    for each v in r.json.Items
        if v.CollectionType <> "livetv"
            n = makeItemNode(v, true)
            n.ShortDescriptionLine1 = ""
            root.appendChild(n)
        end if
        if v.CollectionType = "playlists" then hasPlaylists = true
    end for
    ' Your playlists, even when the server doesn't list a Playlists library.
    if not hasPlaylists
        n = makeItemNode({ Id: "", Name: "Playlists", Type: "CollectionFolder", CollectionType: "playlists" }, true)
        n.ShortDescriptionLine1 = ""
        root.appendChild(n)
    end if
    m.grid.content = root
    if m.top.hasFocus() then m.grid.setFocus(true)
end sub

sub onSelected()
    v = m.grid.content.getChild(m.grid.itemSelected).item
    ct = v.CollectionType
    q = { parentId: v.Id, sortBy: "SortName", sortOrder: "Ascending" }
    if v.Id = "" then q.Delete("parentId")
    if ct = "movies"
        q.includeItemTypes = "Movie"
        q.recursive = true
    else if ct = "tvshows"
        q.includeItemTypes = "Series"
        q.recursive = true
    else if ct = "music"
        q.includeItemTypes = "MusicAlbum"
        q.recursive = true
    else if ct = "playlists"
        q.includeItemTypes = "Playlist"
        q.recursive = true
    else if ct = "boxsets"
        q.includeItemTypes = "BoxSet"
        q.recursive = true
    end if
    m.top.action = { kind: "grid", title: v.Name, query: q }
end sub
