' Ask for movies and shows that aren't on the server yet. If you've connected requests on your phone or any other
' Huefin device, this uses that same sign-in (kept with your Jellyfin account): nothing to type.
sub init()
    m.status = m.top.findNode("status")
    m.buttons = m.top.findNode("buttons")
    m.rows = m.top.findNode("rows")
    m.buttons.observeField("buttonSelected", "onButton")
    m.rows.observeField("rowItemSelected", "onPick")
    m.connected = false
    m.address = ""
    m.results = invalid
    m.mine = []
    m.trending = []
    activate()
end sub

sub onTakeFocus()
    if m.buttons.buttons <> invalid and m.buttons.buttons.Count() > 0 then m.buttons.setFocus(true) else m.top.setFocus(true)
end sub

' ---- Connecting ----

sub activate()
    m.status.text = "Connecting…"
    ' First choice: the server's Huefin DJ plugin connects everyone with their Jellyfin sign-in (nothing to type).
    m.global.seerrVia = false
    jfGet("HuefinDJ/Seerr/Status", invalid, "srv", "onServerStatus")
end sub

sub onServerStatus(e as Object)
    r = e.getData()
    if r.code = 200 and r.json <> invalid and r.json.Enabled = true
        m.global.seerrVia = true
        m.address = m.global.server
        seerrCall("GET", "auth/me", invalid, "me", "onMe")
        return
    end if
    activateOld()
end sub

sub activateOld()
    if m.global.seerrBase <> "" and m.global.seerrCookie <> ""
        m.address = m.global.seerrBase
        seerrCall("GET", "auth/me", invalid, "me", "onMe")
        return
    end if
    jfGet("DisplayPreferences/huefin-requests", { userId: m.global.userId, client: "huefin" }, "prefs", "onShared")
end sub

sub onShared(e as Object)
    r = e.getData()
    p = invalid
    if r.code = 200 and r.json <> invalid then p = r.json.CustomPrefs
    if p <> invalid and p.seerrAddress <> invalid and p.seerrAddress <> ""
        m.address = p.seerrAddress
        while Right(m.address, 1) = "/"
            m.address = Left(m.address, Len(m.address) - 1)
        end while
        m.global.seerrBase = m.address
        cookie = ""
        if p.seerrSession <> invalid then cookie = p.seerrSession
        m.global.seerrCookie = cookie
        if cookie <> ""
            seerrCall("GET", "auth/me", invalid, "me", "onMe")
            return
        end if
    end if
    if m.address = "" then discover() else showConnect("Sign in once here with your Jellyfin password; your other devices then connect by themselves.")
end sub

' Seerr usually runs next to Jellyfin on port 5055.
sub discover()
    host = m.global.server
    i = Instr(1, host, "://")
    if i > 0 then host = Mid(host, i + 3)
    j = Instr(1, host, ":")
    if j > 0 then host = Left(host, j - 1)
    j = Instr(1, host, "/")
    if j > 0 then host = Left(host, j - 1)
    m.trying = "http://" + host + ":5055"
    startRequest(m.trying + "/api/v1/settings/public", "GET", { Accept: "application/json" }, "", "probe", "onProbe")
end sub

sub onProbe(e as Object)
    r = e.getData()
    if r.code = 200 and r.json <> invalid and r.json.initialized = true then m.address = m.trying
    showConnect("Ask for movies and shows that aren't on your server yet. Connected on your phone already? Choose Check again. Otherwise sign in once here with your Jellyfin password.")
end sub

sub onMe(e as Object)
    r = e.getData()
    if r.code = 200 and r.json <> invalid and r.json.id <> invalid
        m.connected = true
        m.canManage = false
        perms = r.json.permissions
        if perms <> invalid and ((perms and 2) <> 0 or (perms and 16) <> 0) then m.canManage = true
        who = r.json.displayName
        if who = invalid then who = m.global.userName
        m.status.text = "Connected as " + who + ". Pick something to request it."
        if m.global.seerrVia = true then m.buttons.buttons = ["Search", "Check again"] else m.buttons.buttons = ["Search", "Check again", "Disconnect"]
        if m.top.hasFocus() then m.buttons.setFocus(true)
        loadLists()
    else if m.global.seerrVia = true
        ' The server couldn't connect this person; fall back to signing in to Seerr directly.
        m.global.seerrVia = false
        activateOld()
    else
        m.global.seerrCookie = ""
        showConnect("Your sign-in to requests has expired. Sign in once here; your other devices pick it up too.")
    end if
end sub

sub showConnect(text as String)
    m.connected = false
    m.rows.visible = false
    addr = m.address
    if addr = "" then addr = "not found yet"
    m.status.text = text
    m.buttons.buttons = ["Sign in with my Jellyfin password", "Address: " + addr, "Check again"]
    if m.top.hasFocus() then m.buttons.setFocus(true)
end sub

sub onButton()
    i = m.buttons.buttonSelected
    if m.connected
        if i = 0
            m.kbdFor = "search"
            showKeyboard("Find a movie or show to request", "", false, "onKeyboard")
        else if i = 1
            m.global.seerrCookie = ""
            m.address = ""
            activate()
        else if i = 2
            seerrCall("POST", "auth/logout", invalid, "logout", "onIgnore")
            m.global.seerrCookie = ""
            saveShared()
            showConnect("Disconnected.")
        end if
    else
        if i = 0
            if m.address = ""
                m.kbdFor = "address"
                showKeyboard("Requests address (for example http://192.168.1.20:5055)", "http://", false, "onKeyboard")
            else
                m.kbdFor = "password"
                showKeyboard("Jellyfin password for " + m.global.userName, "", true, "onKeyboard")
            end if
        else if i = 1
            m.kbdFor = "address"
            start = m.address
            if start = "" then start = "http://"
            showKeyboard("Requests address (Seerr or Jellyseerr)", start, false, "onKeyboard")
        else if i = 2
            m.address = ""
            m.global.seerrBase = ""
            m.global.seerrCookie = ""
            activate()
        end if
    end if
end sub

sub onKeyboard()
    d = m.openDialog
    if d = invalid then return
    pressed = d.buttonSelected
    text = d.text.Trim()
    closeDialog()
    m.buttons.setFocus(true)
    if pressed <> 0 then return
    if m.kbdFor = "address"
        while Right(text, 1) = "/"
            text = Left(text, Len(text) - 1)
        end while
        if text <> "" and Instr(1, text, "://") = 0 then text = "http://" + text
        m.address = text
        showConnect("Now sign in with your Jellyfin password.")
    else if m.kbdFor = "password"
        m.status.text = "Signing in…"
        m.global.seerrBase = m.address
        m.global.seerrCookie = ""
        seerrCall("POST", "auth/jellyfin", { username: m.global.userName, password: text }, "auth", "onAuth")
    else if m.kbdFor = "search"
        if text = "" then return
        m.status.text = "Searching for “" + text + "”…"
        m.lastSearch = text
        seerrCall("GET", "search?query=" + text.EncodeUriComponent() + "&page=1", invalid, "search", "onSearch")
    end if
end sub

sub onAuth(e as Object)
    r = e.getData()
    if r.code = 200 and r.cookie <> ""
        m.global.seerrCookie = r.cookie
        saveShared()
        seerrCall("GET", "auth/me", invalid, "me", "onMe")
    else if r.code = 401 or r.code = 403
        showConnect("Wrong password.")
    else if r.code <= 0
        showConnect("Couldn't reach the requests server at " + m.address + ".")
    else
        showConnect("The requests server answered " + r.code.ToStr() + ".")
    end if
end sub

' Keeps the address and sign-in with your Jellyfin account, so your other devices connect by themselves.
sub saveShared()
    m.saving = true
    jfGet("DisplayPreferences/huefin-requests", { userId: m.global.userId, client: "huefin" }, "prefs", "onSharedForSave")
end sub

sub onSharedForSave(e as Object)
    r = e.getData()
    obj = {}
    if r.code = 200 and r.json <> invalid then obj = r.json
    p = obj.CustomPrefs
    if p = invalid then p = {}
    p.seerrAddress = m.global.seerrBase
    p.seerrSession = m.global.seerrCookie
    obj.CustomPrefs = p
    obj.Id = "huefin-requests"
    obj.Client = "huefin"
    defaults = { SortBy: "SortName", SortOrder: "Ascending", ScrollDirection: "Horizontal", RememberIndexing: false, RememberSorting: false, ShowBackdrop: true, ShowSidebar: false, PrimaryImageHeight: 0, PrimaryImageWidth: 0 }
    for each k in defaults
        if obj[k] = invalid then obj[k] = defaults[k]
    end for
    jfPost("DisplayPreferences/huefin-requests", { userId: m.global.userId, client: "huefin" }, obj, "save", "onIgnore")
end sub

sub onIgnore(e as Object)
end sub

' ---- What's shown ----

sub loadLists()
    seerrCall("GET", "discover/trending?page=1", invalid, "trending", "onTrending")
    seerrCall("GET", "request?take=12&skip=0&sort=added&filter=all", invalid, "requests", "onRequests")
end sub

function toResult(o as Object) as Object
    if o = invalid then return invalid
    mt = o.mediaType
    if mt <> "movie" and mt <> "tv" then return invalid
    t = o.title
    if t = invalid then t = o.name
    if t = invalid then t = "Untitled"
    d = o.releaseDate
    if d = invalid then d = o.firstAirDate
    y = ""
    if d <> invalid and Len(d) >= 4 then y = Left(d, 4)
    st = 0
    if o.mediaInfo <> invalid and o.mediaInfo.status <> invalid then st = o.mediaInfo.status
    ov = o.overview
    if ov = invalid then ov = ""
    return { id: o.id, mediaType: mt, title: t, year: y, posterPath: o.posterPath, status: st, overview: ov }
end function

function statusText(st as Integer) as String
    if st = 5 then return "On your server"
    if st = 4 then return "Partly on your server"
    if st = 3 then return "Requested · on its way"
    if st = 2 then return "Requested · waiting for approval"
    return ""
end function

function resultNode(x as Object) as Object
    n = CreateObject("roSGNode", "ContentNode")
    n.title = x.title
    n.HDPosterUrl = tmdbPoster(x.posterPath)
    s = statusText(x.status)
    if s = "" then s = x.year
    n.ShortDescriptionLine1 = s
    n.addFields({ seerr: x })
    return n
end function

sub onTrending(e as Object)
    r = e.getData()
    m.trending = []
    if r.code = 200 and r.json <> invalid and r.json.results <> invalid
        for each o in r.json.results
            x = toResult(o)
            if x <> invalid then m.trending.Push(x)
        end for
    end if
    build()
end sub

sub onSearch(e as Object)
    r = e.getData()
    m.results = []
    if r.code = 200 and r.json <> invalid and r.json.results <> invalid
        for each o in r.json.results
            x = toResult(o)
            if x <> invalid then m.results.Push(x)
        end for
    end if
    if m.results.Count() = 0 then m.status.text = "Nothing found for “" + m.lastSearch + "”." else m.status.text = "Results for “" + m.lastSearch + "”."
    build()
    if m.results.Count() > 0 then m.rows.setFocus(true)
end sub

sub onRequests(e as Object)
    r = e.getData()
    m.mine = []
    m.pendingDetails = 0
    if r.code = 200 and r.json <> invalid and r.json.results <> invalid
        for each q in r.json.results
            if q.media <> invalid and q.media.tmdbId <> invalid
                by = ""
                if q.requestedBy <> invalid and q.requestedBy.displayName <> invalid then by = q.requestedBy.displayName
                mst = 0
                if q.media.status <> invalid then mst = q.media.status
                x = { id: q.media.tmdbId, requestId: q.id, requestStatus: q.status, mediaType: q.media.mediaType, title: "…", year: "", posterPath: invalid, status: mst, overview: "", by: by }
                m.mine.Push(x)
                path = "movie/"
                if x.mediaType = "tv" then path = "tv/"
                m.pendingDetails = m.pendingDetails + 1
                seerrCall("GET", path + x.id.ToStr(), invalid, (m.mine.Count() - 1).ToStr(), "onRequestDetail")
            end if
        end for
    end if
    if m.pendingDetails = 0 then build()
end sub

sub onRequestDetail(e as Object)
    r = e.getData()
    i = r.tag.ToInt()
    if r.code = 200 and r.json <> invalid and i < m.mine.Count()
        x = m.mine[i]
        t = r.json.title
        if t = invalid then t = r.json.name
        if t <> invalid then x.title = t
        x.posterPath = r.json.posterPath
        if r.json.overview <> invalid then x.overview = r.json.overview
    end if
    m.pendingDetails = m.pendingDetails - 1
    if m.pendingDetails <= 0 then build()
end sub

sub build()
    root = CreateObject("roSGNode", "ContentNode")
    m.rowKinds = []
    if m.results <> invalid and m.results.Count() > 0 then addRow(root, "Results", m.results, "result")
    if m.mine.Count() > 0
        t = "Your requests"
        if m.canManage then t = "Recent requests"
        addRow(root, t, m.mine, "request")
    end if
    if m.trending.Count() > 0 then addRow(root, "Trending", m.trending, "result")
    m.rows.content = root
    m.rows.visible = root.getChildCount() > 0
end sub

sub addRow(root as Object, title as String, list as Object, kind as String)
    row = root.createChild("ContentNode")
    row.title = title
    for each x in list
        n = resultNode(x)
        if kind = "request"
            label = "Approved · on its way"
            if x.requestStatus = 1 then label = "Waiting for approval"
            if x.requestStatus = 3 then label = "Declined"
            if x.status >= 4 then label = "On your server"
            n.ShortDescriptionLine1 = label
        end if
        row.appendChild(n)
    end for
    m.rowKinds.Push(kind)
end sub

sub onPick()
    s = m.rows.rowItemSelected
    m.picked = m.rows.content.getChild(s[0]).getChild(s[1]).seerr
    m.pickedKind = m.rowKinds[s[0]]
    x = m.picked
    ov = x.overview
    if Len(ov) > 260 then ov = Left(ov, 257) + "…"
    m.choiceActions = []
    labels = []
    if m.pickedKind = "request" and m.canManage and x.requestStatus = 1
        labels = ["Approve", "Decline", "Close"]
        m.choiceActions = ["approve", "decline", "close"]
        if x.by <> "" then ov = "Requested by " + x.by + ". " + ov
    else if x.status < 2 and m.pickedKind = "result"
        if x.mediaType = "tv" then labels.Push("Request all seasons") else labels.Push("Request it")
        m.choiceActions.Push("request")
        labels.Push("Close")
        m.choiceActions.Push("close")
    else
        st = statusText(x.status)
        if st <> "" then ov = st + ". " + ov
        labels = ["Close"]
        m.choiceActions = ["close"]
    end if
    title = x.title
    if x.year <> "" then title = title + " (" + x.year + ")"
    showChoice(title, ov, labels, "onChoice")
end sub

sub onChoice()
    i = m.openDialog.buttonSelected
    closeDialog()
    m.rows.setFocus(true)
    a = m.choiceActions[i]
    x = m.picked
    if a = "request"
        body = { mediaType: "movie", mediaId: x.id }
        if x.mediaType = "tv" then body = { mediaType: "tv", mediaId: x.id, seasons: "all" }
        seerrCall("POST", "request", body, "req", "onRequested")
    else if a = "approve"
        seerrCall("POST", "request/" + x.requestId.ToStr() + "/approve", invalid, "approve", "onManaged")
    else if a = "decline"
        seerrCall("POST", "request/" + x.requestId.ToStr() + "/decline", invalid, "decline", "onManaged")
    end if
end sub

sub onRequested(e as Object)
    r = e.getData()
    if r.code >= 200 and r.code < 300
        toast("Requested " + m.picked.title + ".")
        m.picked.status = 2
        loadLists()
    else
        toast("Couldn't request that (" + r.code.ToStr() + ").")
    end if
end sub

sub onManaged(e as Object)
    r = e.getData()
    if r.code >= 200 and r.code < 300
        if r.tag = "approve" then toast("Approved.") else toast("Declined.")
        loadLists()
    else
        toast("Couldn't do that (" + r.code.ToStr() + ").")
    end if
end sub

function onKeyEvent(key as String, press as Boolean) as Boolean
    if not press then return false
    if key = "down" and m.buttons.isInFocusChain() and m.rows.visible
        m.rows.setFocus(true)
        return true
    else if key = "up" and m.rows.isInFocusChain()
        m.buttons.setFocus(true)
        return true
    end if
    return false
end function
