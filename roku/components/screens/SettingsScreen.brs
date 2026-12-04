' Settings: who's signed in, streaming quality, open-source licences, sign out.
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
        m.top.action = { kind: "licences" }
    else if i = 3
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
