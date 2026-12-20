sub init()
    m.top.backgroundColor = "0x07060FFF"
    m.top.backgroundURI = ""
    m.content = m.top.findNode("content")
    m.rail = m.top.findNode("rail")
    m.menu = m.top.findNode("menu")
    m.toastBox = m.top.findNode("toastBox")
    m.toastText = m.top.findNode("toastText")
    m.toastTimer = m.top.findNode("toastTimer")
    m.toastTimer.observeField("fire", "onToastDone")
    m.global.observeField("toast", "onToast")
    m.stack = []
    ' Watches that the remote always controls something on screen (see onFocusCheck).
    m.focusLost = 0
    m.focusReports = 0
    m.lastMove = "start"
    m.focusTimer = m.top.findNode("focusTimer")
    m.focusTimer.observeField("fire", "onFocusCheck")
    m.focusTimer.control = "start"
    m.tabs = [
        { name: "Home", comp: "HomeScreen" }, { name: "Library", comp: "LibraryScreen" },
        { name: "Live TV", comp: "LiveTvScreen" }, { name: "Search", comp: "SearchScreen" },
        { name: "Requests", comp: "RequestsScreen" }, { name: "Settings", comp: "SettingsScreen" }
    ]
    ' December and January: Huefin Rewind gets its own spot on the menu, just above Settings.
    if rewindFeaturedYear() > 0
        settingsTab = m.tabs.Pop()
        m.tabs.Push({ name: "Rewind " + rewindFeaturedYear().ToStr(), comp: "RewindHubScreen" })
        m.tabs.Push(settingsTab)
    end if
    root = CreateObject("roSGNode", "ContentNode")
    for each t in m.tabs
        c = root.createChild("ContentNode")
        c.title = t.name
    end for
    m.menu.content = root
    m.menu.observeField("itemSelected", "onMenuSelected")
    m.currentTab = -1
    ' Roku measures start-up with these signals: launch done, and the sign-in screen counted separately.
    m.launchSignalled = false
    m.signInSignalled = false
    m.pendingItem = ""
    m.top.observeField("launchItem", "onLaunchItem")

    ' Signed in before? Check the sign-in still works, then go straight to Home.
    server = regRead("server")
    token = regRead("token")
    if server <> "" and token <> ""
        ' An http:// web address (older build) would redirect to https and lose the sign-in on the way.
        re = CreateObject("roRegex", "^http://[^/:]*[a-zA-Z][^/:]*\.[a-zA-Z]{2,}(/.*)?$", "")
        if re.IsMatch(server) then server = "https://" + Mid(server, 8)
        m.global.server = server
        m.global.token = token
        m.global.userId = regRead("userId")
        m.global.userName = regRead("userName")
        m.global.serverName = regRead("serverName")
        jfGet("Users/Me", invalid, "me", "onMe")
    else
        showLogin()
    end if
end sub

sub onMe(e as Object)
    r = e.getData()
    if r.code = 200 and r.json <> invalid
        m.global.userId = r.json.Id
        m.global.userName = r.json.Name
        showTab(0)
    else if r.code = 401
        regWrite("token", "")
        m.global.token = ""
        showLogin()
    else
        ' Server unreachable right now: show Home anyway (it says so and retries).
        showTab(0)
    end if
end sub

sub showLogin()
    clearStack()
    s = CreateObject("roSGNode", "LoginScreen")
    push(s, true)
    if not m.launchSignalled and not m.signInSignalled
        m.top.signalBeacon("AppDialogInitiate")
        m.signInSignalled = true
    end if
end sub

sub showTab(i as Integer)
    clearStack()
    m.currentTab = i
    m.menu.jumpToItem = i
    s = CreateObject("roSGNode", m.tabs[i].comp)
    push(s, false)
    if m.signInSignalled
        m.top.signalBeacon("AppDialogComplete")
        m.signInSignalled = false
    end if
    if not m.launchSignalled
        m.top.signalBeacon("AppLaunchComplete")
        m.launchSignalled = true
    end if
    if m.pendingItem <> ""
        id = m.pendingItem
        m.pendingItem = ""
        openById(id)
    end if
end sub

' Opened from Roku search or voice ("play ... on Huefin"): show that item once signed in.
sub onLaunchItem()
    id = m.top.launchItem
    if id = invalid or id = "" then return
    if m.global.token <> "" and m.currentTab >= 0
        openById(id)
    else
        m.pendingItem = id
    end if
end sub

sub openById(id as String)
    jfGet("Users/" + m.global.userId + "/Items/" + id, invalid, "launchItem", "onLaunchItemLoaded")
end sub

sub onLaunchItemLoaded(e as Object)
    r = e.getData()
    if r <> invalid and r.code = 200 and r.json <> invalid then openItem(r.json)
end sub

sub onMenuSelected()
    showTab(m.menu.itemSelected)
end sub

sub clearStack()
    for each s in m.stack
        s.unobserveField("action")
        m.content.removeChild(s)
    end for
    m.stack = []
end sub

sub push(s as Object, full as Boolean)
    if m.stack.Count() > 0 then m.stack[m.stack.Count() - 1].visible = false
    s.addFields({ fullScreen: full })
    if full then s.translation = [0, 0] else s.translation = [340, 0]
    m.rail.visible = not full
    m.content.appendChild(s)
    m.stack.Push(s)
    s.observeField("action", "onAction")
    s.takeFocus = true
end sub

sub pop()
    if m.stack.Count() <= 1 then return
    s = m.stack.Pop()
    s.unobserveField("action")
    s.visible = false
    top = m.stack[m.stack.Count() - 1]
    m.lastMove = "back from " + s.subtype() + " to " + top.subtype()
    m.rail.visible = not top.fullScreen
    top.visible = true
    ' Hand the remote to the page underneath before taking the old page away: removing a page that still has the
    ' remote can leave it with nothing to control.
    top.takeFocus = true
    m.content.removeChild(s)
end sub

' Safety net: if neither the menu nor the page on screen has the remote for about a second, give it back to the page
' (otherwise every button does nothing and only restarting the app helps). Reported, so we can see when it happens.
sub onFocusCheck()
    if m.stack.Count() = 0 or m.top.dialog <> invalid
        m.focusLost = 0
        return
    end if
    top = m.stack[m.stack.Count() - 1]
    if top.isInFocusChain() or (m.rail.visible and m.menu.isInFocusChain())
        m.focusLost = 0
        return
    end if
    m.focusLost = m.focusLost + 1
    if m.focusLost < 2 then return
    m.focusLost = 0
    top.takeFocus = true
    if m.focusReports < 3 and m.global.token <> ""
        m.focusReports = m.focusReports + 1
        sendReport("(menus)", "the remote had nothing to control; Huefin gave it back to the page", ["page: " + top.subtype(), "last move: " + m.lastMove])
    end if
end sub

sub onAction(e as Object)
    a = e.getData()
    if a = invalid or a.kind = invalid then return
    if a.kind = "back"
        pop()
    else if a.kind = "menu"
        if m.rail.visible then m.menu.setFocus(true)
    else if a.kind = "signedIn"
        regWrite("server", m.global.server)
        regWrite("token", m.global.token)
        regWrite("userId", m.global.userId)
        regWrite("userName", m.global.userName)
        regWrite("serverName", m.global.serverName)
        showTab(0)
    else if a.kind = "signOut"
        regWrite("token", "")
        m.global.token = ""
        m.global.seerrBase = ""
        m.global.seerrCookie = ""
        m.global.seerrVia = false
        showLogin()
    else if a.kind = "play"
        play(a)
    else if a.kind = "rewind"
        r = CreateObject("roSGNode", "RewindScreen")
        push(r, true)
        r.params = { year: a.year }
    else if a.kind = "rewindHub"
        push(CreateObject("roSGNode", "RewindHubScreen"), false)
    else if a.kind = "licences"
        push(CreateObject("roSGNode", "LicencesScreen"), false)
    else if a.kind = "grid"
        g = CreateObject("roSGNode", "GridScreen")
        g.params = { title: a.title, query: a.query }
        push(g, false)
    else if a.kind = "open"
        openItem(a.item)
    end if
end sub

' Plays one title, or a list from a chosen entry (a playlist or album): songs on the music screen, the rest in the
' video player. A list with both keeps the kind of the chosen entry.
sub play(a as Object)
    q = a.queue
    idx = 0
    if a.index <> invalid then idx = a.index
    if q = invalid
        if a.item = invalid then return
        q = [a.item]
        idx = 0
    end if
    if idx < 0 or idx >= q.Count() then idx = 0
    audio = q[idx].MediaType = "Audio"
    kept = []
    start = 0
    for i = 0 to q.Count() - 1
        isAudio = q[i].MediaType = "Audio"
        if isAudio = audio
            if i = idx then start = kept.Count()
            kept.Push(q[i])
        end if
    end for
    if audio
        s = CreateObject("roSGNode", "MusicScreen")
        s.params = { queue: kept, index: start }
        push(s, true)
        return
    end if
    p = CreateObject("roSGNode", "PlayerScreen")
    params = { item: a.item, startTicks: 0 }
    if a.startTicks <> invalid then params.startTicks = a.startTicks
    if a.mediaSourceId <> invalid then params.mediaSourceId = a.mediaSourceId
    if a.queue <> invalid
        ' A playlist: played in order (next / previous in the player's options).
        params.queue = kept
        params.index = start
    end if
    p.params = params
    push(p, true)
end sub

sub openItem(item as Object)
    t = item.Type
    if t = "Audio"
        play({ item: item })
        return
    end if
    if t = "MusicArtist"
        g = CreateObject("roSGNode", "GridScreen")
        name = item.Name
        if name = invalid then name = ""
        g.params = { title: name, query: { artistIds: item.Id, includeItemTypes: "MusicAlbum", recursive: true, sortBy: "ProductionYear,SortName", sortOrder: "Descending" } }
        push(g, false)
        return
    end if
    if t = "TvChannel"
        p = CreateObject("roSGNode", "PlayerScreen")
        p.params = { item: item, startTicks: 0 }
        push(p, true)
    else if t = "Playlist" or t = "MusicAlbum"
        pl = CreateObject("roSGNode", "PlaylistScreen")
        pl.params = { item: item }
        push(pl, false)
    else if t = "Movie" or t = "Series" or t = "Episode" or t = "Video" or t = "MusicVideo"
        d = CreateObject("roSGNode", "DetailScreen")
        d.params = { item: item }
        push(d, false)
    else
        g = CreateObject("roSGNode", "GridScreen")
        name = item.Name
        if name = invalid then name = ""
        g.params = { title: name, query: { parentId: item.Id } }
        push(g, false)
    end if
end sub

function onKeyEvent(key as String, press as Boolean) as Boolean
    if not press then return false
    if key = "left"
        if m.rail.visible and not m.menu.hasFocus()
            m.menu.setFocus(true)
            return true
        end if
    else if key = "right"
        if m.menu.hasFocus() and m.stack.Count() > 0
            m.stack[m.stack.Count() - 1].takeFocus = true
            return true
        end if
    else if key = "back"
        if m.stack.Count() > 1
            pop()
            return true
        end if
        if m.rail.visible and not m.menu.hasFocus()
            m.menu.setFocus(true)
            return true
        end if
        if m.menu.hasFocus() and m.currentTab <> 0
            showTab(0)
            m.menu.setFocus(true)
            return true
        end if
    end if
    return false
end function

sub onToast()
    t = m.global.toast
    if t = "" then return
    m.toastText.text = t
    m.toastBox.visible = true
    m.toastTimer.control = "stop"
    m.toastTimer.control = "start"
end sub

sub onToastDone()
    m.toastBox.visible = false
    m.global.toast = ""
end sub
