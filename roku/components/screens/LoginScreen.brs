sub init()
    m.message = m.top.findNode("message")
    m.code = m.top.findNode("code")
    m.buttons = m.top.findNode("buttons")
    m.poll = m.top.findNode("poll")
    m.poll.observeField("fire", "onPoll")
    m.buttons.observeField("buttonSelected", "onButton")
    m.server = regRead("server")
    m.user = regRead("userName")
    m.secret = ""
    m.httpFallback = ""
    ' Saved from an older build as http:// on a web address: move it to https.
    if LCase(Left(m.server, 7)) = "http://" and not isLocalHost(Mid(m.server, 8)) then m.server = "https://" + Mid(m.server, 8)
    render()
end sub

sub onTakeFocus()
    m.buttons.setFocus(true)
end sub

sub render()
    labels = []
    if m.server = ""
        labels.Push("Enter your server address")
    else
        labels.Push("Server: " + m.server)
        labels.Push("Sign in with a code")
        labels.Push("Sign in with username and password")
    end if
    m.buttons.buttons = labels
end sub

sub onButton()
    i = m.buttons.buttonSelected
    if i = 0
        start = m.server
        if start = "" then start = "http://"
        m.kbdFor = "server"
        showKeyboard("Server address (for example http://192.168.1.20:8096)", start, false, "onKeyboard")
    else if i = 1
        startQuickConnect()
    else if i = 2
        m.kbdFor = "user"
        showKeyboard("Username", m.user, false, "onKeyboard")
    end if
end sub

sub onKeyboard()
    d = m.openDialog
    if d = invalid then return
    pressed = d.buttonSelected
    text = d.text
    closeDialog()
    if pressed <> 0 then return
    if m.kbdFor = "server"
        s = text.Trim()
        while Right(s, 1) = "/"
            s = Left(s, Len(s) - 1)
        end while
        ' A web address goes straight to https: servers behind a proxy (Caddy, nginx) redirect plain http to it, and
        ' the Roku drops the sign-in details when it follows that redirect.
        if s <> "" and Instr(1, s, "://") = 0
            if isLocalHost(s) then s = "http://" + s else s = "https://" + s
        else if LCase(Left(s, 7)) = "http://" and not isLocalHost(Mid(s, 8))
            s = "https://" + Mid(s, 8)
            m.httpFallback = "http://" + Mid(s, 9)
        end if
        m.message.text = "Checking " + s + "…"
        m.trying = s
        startRequest(s + "/System/Info/Public", "GET", invalid, "", "info", "onInfo")
    else if m.kbdFor = "user"
        m.user = text.Trim()
        m.kbdFor = "password"
        showKeyboard("Password for " + m.user, "", true, "onKeyboard")
    else if m.kbdFor = "password"
        m.message.text = "Signing in…"
        m.global.server = m.server
        jfPost("Users/AuthenticateByName", invalid, { Username: m.user, Pw: text }, "auth", "onAuth")
    end if
end sub

sub onInfo(e as Object)
    r = e.getData()
    if r.code = 200 and r.json <> invalid
        m.server = m.trying
        m.global.server = m.server
        m.global.serverName = r.json.ServerName
        m.message.text = "Found " + r.json.ServerName + ". Sign in with a code from your phone, or your username and password."
        render()
        m.buttons.focusButton = 1
    else if m.httpFallback <> invalid and m.httpFallback <> ""
        m.trying = m.httpFallback
        m.httpFallback = ""
        startRequest(m.trying + "/System/Info/Public", "GET", invalid, "", "info", "onInfo")
    else
        m.message.text = "Couldn't reach a Jellyfin server at " + m.trying + ". Check the address (include :8096 for a home server)."
    end if
end sub

' An IP address, "localhost", a name with no dots, or anything with a port number: a home-network address.
function isLocalHost(hostPart as String) as Boolean
    h = hostPart
    i = Instr(1, h, "/")
    if i > 0 then h = Left(h, i - 1)
    if Instr(1, h, ":") > 0 then return true
    if Instr(1, h, ".") = 0 then return true
    re = CreateObject("roRegex", "^\d+\.\d+\.\d+\.\d+$", "")
    return re.IsMatch(h)
end function

' Quick Connect: show a code; approve it in Huefin (or Jellyfin) on your phone, signed in as you.
sub startQuickConnect()
    m.global.server = m.server
    m.message.text = "Getting a code…"
    jfPost("QuickConnect/Initiate", invalid, invalid, "qc", "onQcStart")
end sub

sub onQcStart(e as Object)
    r = e.getData()
    if r.code = 200 and r.json <> invalid and r.json.Secret <> invalid
        m.secret = r.json.Secret
        m.code.text = r.json.Code
        m.code.visible = true
        m.message.text = "On your phone, open Huefin (or Jellyfin) → Settings → Quick Connect, and enter this code:"
        m.poll.control = "start"
    else if r.code = 401 or r.code = 403
        m.message.text = "Quick Connect is off on this server (Dashboard → General → Quick Connect). Use your username and password instead."
    else
        m.message.text = "Couldn't get a code (" + r.code.ToStr() + "). Use your username and password instead."
    end if
end sub

sub onPoll()
    if m.secret = "" then return
    jfGet("QuickConnect/Connect", { secret: m.secret }, "qcpoll", "onQcPoll")
end sub

sub onQcPoll(e as Object)
    r = e.getData()
    if r.code = 200 and r.json <> invalid and r.json.Authenticated = true
        m.poll.control = "stop"
        jfPost("Users/AuthenticateWithQuickConnect", invalid, { Secret: m.secret }, "qcauth", "onAuth")
    else if r.code = 404 or r.code = 401
        m.poll.control = "stop"
        m.code.visible = false
        m.message.text = "That code expired. Choose Sign in with a code to get a new one."
    end if
end sub

sub onAuth(e as Object)
    r = e.getData()
    if r.code = 200 and r.json <> invalid and r.json.AccessToken <> invalid
        m.poll.control = "stop"
        m.global.token = r.json.AccessToken
        m.global.userId = r.json.User.Id
        m.global.userName = r.json.User.Name
        m.top.action = { kind: "signedIn" }
    else if r.code = 401
        m.message.text = "Wrong username or password."
    else
        m.message.text = "Couldn't sign in (" + r.code.ToStr() + ")."
    end if
end sub
