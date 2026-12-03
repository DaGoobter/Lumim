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
    m.tabs = [
        { name: "Home", comp: "HomeScreen" }, { name: "Library", comp: "LibraryScreen" },
        { name: "Live TV", comp: "LiveTvScreen" }, { name: "Search", comp: "SearchScreen" },
        { name: "Requests", comp: "RequestsScreen" }, { name: "Settings", comp: "SettingsScreen" }
    ]
    root = CreateObject("roSGNode", "ContentNode")
    for each t in m.tabs
        c = root.createChild("ContentNode")
        c.title = t.name
    end for
    m.menu.content = root
    m.menu.observeField("itemSelected", "onMenuSelected")
    m.currentTab = -1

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
end sub

sub showTab(i as Integer)
    clearStack()
    m.currentTab = i
    m.menu.jumpToItem = i
    s = CreateObject("roSGNode", m.tabs[i].comp)
    push(s, false)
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
    m.content.removeChild(s)
    top = m.stack[m.stack.Count() - 1]
    m.rail.visible = not top.fullScreen
    top.visible = true
    top.takeFocus = true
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
        showLogin()
    else if a.kind = "play"
        p = CreateObject("roSGNode", "PlayerScreen")
        params = { item: a.item, startTicks: 0 }
        if a.startTicks <> invalid then params.startTicks = a.startTicks
        if a.queue <> invalid
            ' A playlist: played in order (next / previous in the player's options).
            params.queue = a.queue
            params.index = 0
            if a.index <> invalid then params.index = a.index
        end if
        p.params = params
        push(p, true)
    else if a.kind = "grid"
        g = CreateObject("roSGNode", "GridScreen")
        g.params = { title: a.title, query: a.query }
        push(g, false)
    else if a.kind = "open"
        openItem(a.item)
    end if
end sub

sub openItem(item as Object)
    t = item.Type
    if t = "TvChannel"
        p = CreateObject("roSGNode", "PlayerScreen")
        p.params = { item: item, startTicks: 0 }
        push(p, true)
    else if t = "Playlist"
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
