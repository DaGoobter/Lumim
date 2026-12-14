' Huefin Rewind: open a year's story, and choose whether to share with the others on this server.
sub init()
    m.buttons = m.top.findNode("buttons")
    m.note = m.top.findNode("note")
    m.buttons.observeField("buttonSelected", "onButton")
    m.years = rewindYears()
    m.sharing = invalid
    render()
    probe = rewindFeaturedYear()
    if probe = 0 and m.years.Count() > 0 then probe = m.years[0]
    if probe = 0 then probe = CreateObject("roDateTime").GetYear()
    jfGet("HuefinDJ/Rewind/" + probe.ToStr(), invalid, "probe", "onProbe")
end sub

sub onTakeFocus()
    m.buttons.setFocus(true)
end sub

sub render()
    labels = []
    for each y in m.years
        if y = rewindFeaturedYear() then labels.Push("Your " + y.ToStr() + " Rewind") else labels.Push("Rewind " + y.ToStr())
    end for
    if m.sharing <> invalid
        if m.sharing then labels.Push("Share my Rewind on this server: On") else labels.Push("Share my Rewind on this server: Off")
    end if
    if labels.Count() = 0 then labels.Push("Your first Rewind arrives in December")
    m.buttons.buttons = labels
    note = "Rewind comes out every December and stays here afterwards."
    if m.sharing <> invalid then note = note + " People who share see each other in Rewind (watch twin, server awards). Nobody who doesn't share is ever named."
    if m.noPlugin = true then note = "Rewind needs the Huefin DJ plugin on your server. Ask its admin to add it (Dashboard, Plugins)."
    m.note.text = note
end sub

sub onProbe(e as Object)
    r = e.getData()
    if r.code = 200 and r.json <> invalid
        m.sharing = (r.json.sharing = true)
    else
        m.noPlugin = true
    end if
    render()
end sub

sub onButton()
    i = m.buttons.buttonSelected
    if i < m.years.Count()
        m.top.action = { kind: "rewind", year: m.years[i] }
    else if m.sharing <> invalid and i = m.years.Count()
        want = not m.sharing
        q = { share: "false" }
        if want then q = { share: "true" }
        m.want = want
        jfPost("HuefinDJ/Rewind/Sharing", q, invalid, "share", "onShared")
    end if
end sub

sub onShared(e as Object)
    r = e.getData()
    if r.code >= 200 and r.code < 300 then m.sharing = m.want else toast("Couldn't change that right now.")
    render()
    m.buttons.focusButton = m.years.Count()
end sub
