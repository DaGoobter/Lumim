' Settings: who's signed in, streaming quality, send feedback, open-source licences, sign out.
sub init()
    m.buttons = m.top.findNode("buttons")
    m.buttons.observeField("buttonSelected", "onButton")
    m.top.findNode("version").text = "Huefin for Roku " + m.global.appVersion + " (beta)"
    m.qualities = [
        { label: "Maximum (original file)", bps: 120000000 }, { label: "40 Mbps", bps: 40000000 }, { label: "20 Mbps", bps: 20000000 },
        { label: "10 Mbps", bps: 10000000 }, { label: "4 Mbps", bps: 4000000 }
    ]
    render()
end sub

sub onTakeFocus()
    m.buttons.setFocus(true)
end sub

function qualityLabel() as String
    b = regRead("bitrate", "120000000").ToInt()
    for each q in m.qualities
        if q.bps = b then return q.label
    end for
    return "Maximum (original file)"
end function

sub render()
    sn = m.global.serverName
    if sn = "" then sn = m.global.server
    m.buttons.buttons = [
        "Signed in as " + m.global.userName + " on " + sn,
        "Streaming quality: " + qualityLabel(),
        "Huefin Rewind",
        "Send feedback",
        "Open-source licences",
        "Sign out"
    ]
end sub

sub onButton()
    i = m.buttons.buttonSelected
    if i = 1
        labels = []
        for each q in m.qualities
            labels.Push(q.label)
        end for
        showChoice("Streaming quality", "Keep Maximum at home. Lower it only if playback stutters away from home.", labels, "onQuality")
    else if i = 2
        m.top.action = { kind: "rewindHub" }
    else if i = 3
        askFeedback()
    else if i = 4
        m.top.action = { kind: "licences" }
    else if i = 5
        showChoice("Sign out?", "You can sign back in any time.", ["Sign out", "Cancel"], "onSignOut")
    end if
end sub

sub onQuality()
    i = m.openDialog.buttonSelected
    closeDialog()
    if i >= 0 and i < m.qualities.Count() then regWrite("bitrate", m.qualities[i].bps.ToStr())
    render()
    m.buttons.setFocus(true)
end sub

sub onSignOut()
    i = m.openDialog.buttonSelected
    closeDialog()
    if i = 0
        jfPost("Sessions/Logout", invalid, invalid, "out", "onOut")
    else
        m.buttons.setFocus(true)
    end if
end sub

sub onOut(e as Object)
    m.top.action = { kind: "signOut" }
end sub

' ---- Send feedback: a bug, an idea, anything; it goes to whoever runs this server (Huefin DJ plugin's page). ----

sub askFeedback()
    d = CreateObject("roSGNode", "StandardKeyboardDialog")
    if d <> invalid
        d.message = ["A bug, an idea, anything. It goes to whoever runs this Jellyfin server, with the app version and Roku model."]
    else
        d = CreateObject("roSGNode", "KeyboardDialog")
        d.message = "A bug, an idea, anything. It goes to whoever runs this Jellyfin server."
    end if
    d.title = "Send feedback"
    d.buttons = ["Send", "Cancel"]
    d.observeField("buttonSelected", "onFeedbackButton")
    m.top.getScene().dialog = d
    m.openDialog = d
end sub

sub onFeedbackButton()
    d = m.openDialog
    if d = invalid then return
    i = d.buttonSelected
    text = d.text
    closeDialog()
    if i = 0 and text <> invalid and text.Trim() <> ""
        info = CreateObject("roDeviceInfo")
        jfPost("HuefinDJ/Feedback", invalid, { Text: text.Trim(), App: "Huefin for Roku", Version: m.global.appVersion, Device: info.GetModelDisplayName(), Screen: "" }, "feedback", "onFeedbackSent")
    end if
    m.buttons.setFocus(true)
end sub

sub onFeedbackSent(e as Object)
    resp = e.getData()
    if resp <> invalid and resp.code <> invalid and resp.code >= 200 and resp.code < 300
        toast("Thanks! Your feedback was sent.")
    else
        toast("Couldn't send it. The server needs the Huefin DJ plugin (Dashboard, Plugins).")
    end if
end sub
