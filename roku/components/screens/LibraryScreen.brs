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
    ' Libraries without their own picture (music and book libraries often) show a cover from inside them.
    for i = 0 to root.getChildCount() - 1
        n = root.getChild(i)
        if n.HDPosterUrl = invalid or n.HDPosterUrl = "" then coverFor(n.item, i)
    end for
end sub

sub coverFor(v as Object, index as Integer)
    types = { music: "MusicAlbum", books: "Book,AudioBook", tvshows: "Series", movies: "Movie", musicvideos: "MusicVideo", playlists: "Playlist", boxsets: "BoxSet" }
    ct = v.CollectionType
    t = invalid
    if ct <> invalid then t = types.Lookup(ct)
    if t = invalid then t = "Movie,Series,MusicAlbum,Book,AudioBook,Video"
    q = { userId: m.global.userId, recursive: true, includeItemTypes: t, imageTypes: "Primary", sortBy: "DateCreated,SortName",
          sortOrder: "Descending", limit: 1, enableImageTypes: "Primary,Backdrop", enableUserData: false }
    if v.Id <> invalid and v.Id <> "" then q.parentId = v.Id
    jfGet("Items", q, "cover:" + index.ToStr(), "onCover")
end sub

sub onCover(e as Object)
    r = e.getData()
    if r.code <> 200 or r.json = invalid or r.json.Items = invalid or r.json.Items.Count() = 0 then return
    index = Mid(r.tag, 7).ToInt()
    if m.grid.content = invalid or index >= m.grid.content.getChildCount() then return
    it = r.json.Items[0]
    ' A wide backdrop when the item has one (movies, shows), otherwise its cover (albums, books).
    url = ""
    if it.BackdropImageTags <> invalid and it.BackdropImageTags.Count() > 0 then url = imageUrl(it.Id, "Backdrop", 600)
    if url = "" then url = imageUrl(it.Id, "Primary", 600)
    n = m.grid.content.getChild(index)
    n.HDPosterUrl = url
    n.FHDPosterUrl = url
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
