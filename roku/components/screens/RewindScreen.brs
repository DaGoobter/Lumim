' Huefin Rewind on Roku: the same recap as every Huefin app (worked out by the server's Huefin DJ plugin), one slide at a
' time. Left/right move, OK goes on (or shares, on the "together" slide), Back closes.
sub init()
    m.bg = m.top.findNode("bg")
    m.glow = m.top.findNode("glow")
    m.art = m.top.findNode("art")
    m.body = m.top.findNode("body")
    m.bars = m.top.findNode("bars")
    m.status = m.top.findNode("status")
    m.index = 0
    m.d = invalid
    m.top.observeField("params", "onParams")
end sub

sub onParams()
    m.year = m.top.params.year
    jfGet("HuefinDJ/Rewind/" + m.year.ToStr(), invalid, "rewind", "onData")
end sub

sub onTakeFocus()
    m.top.setFocus(true)
end sub

sub onData(e as Object)
    r = e.getData()
    if r.code <> 200 or r.json = invalid
        m.status.text = "Rewind needs the Huefin DJ plugin on your server." + Chr(10) + "Ask its admin to add it (Dashboard, Plugins)."
        return
    end if
    if r.json.titles = invalid or r.json.titles = 0
        m.status.text = "Nothing yet for " + m.year.ToStr() + "." + Chr(10) + "Finish a movie or an episode and it will show up here."
        return
    end if
    m.status.visible = false
    m.d = r.json
    show()
end sub

function slides() as Object
    d = m.d
    s = ["intro", "hours"]
    if busiestMonth() >= 0 then s.Push("months")
    if d.topShows <> invalid and d.topShows.Count() > 0 then s.Push("shows")
    if d.topMovies <> invalid and d.topMovies.Count() > 0 then s.Push("movies")
    if d.topGenres <> invalid and d.topGenres.Count() > 0 then s.Push("genres")
    if d.binge <> invalid or d.busiestDay <> invalid then s.Push("days")
    if d.first <> invalid or d.favoriteDevice <> invalid or d.rewatches > 0 then s.Push("little")
    s.Push("persona")
    if d.server <> invalid and d.server.people >= 2 then s.Push("together")
    s.Push("summary")
    return s
end function

function busiestMonth() as Integer
    best = -1
    top = 0
    for i = 0 to m.d.months.Count() - 1
        if m.d.months[i] > top then
            top = m.d.months[i]
            best = i
        end if
    end for
    return best
end function

' 1915 -> "1,915"
function fmt(n as Dynamic) as String
    t = Int(n).ToStr()
    out = ""
    while Len(t) > 3
        out = "," + Right(t, 3) + out
        t = Left(t, Len(t) - 3)
    end while
    return t + out
end function

function monthName(i as Integer) as String
    names = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
    if i < 0 or i > 11 then return ""
    return names[i]
end function

function pretty(s as Object) as String
    if s = invalid then return ""
    p = s.Split("-")
    if p.Count() < 3 then return s
    return monthName(p[1].ToInt() - 1) + " " + p[2].ToInt().ToStr()
end function

function hue(name as String) as String
    c = { intro: "0xFF4D6DFF", hours: "0xFFA62BFF", months: "0xFFE45CFF", shows: "0x3DA9FFFF", movies: "0x9B5CFFFF", genres: "0x3EF0A0FF", days: "0xFF4D6DFF", little: "0x3DA9FFFF", persona: "0x9B5CFFFF", together: "0x3EF0A0FF", summary: "0xFFA62BFF" }
    return c[name]
end function

function tint(name as String) as String
    c = { intro: "0x1E0A1AFF", hours: "0x1F1308FF", months: "0x1C1A0AFF", shows: "0x0A1522FF", movies: "0x150C24FF", genres: "0x0A1C16FF", days: "0x1E0A1AFF", little: "0x0A1522FF", persona: "0x150C24FF", together: "0x0A1C16FF", summary: "0x1F1308FF" }
    return c[name]
end function

sub addLine(text as String, size as Integer, color = "0xF6F4FFFF" as String, bold = false as Boolean, width = 1680 as Integer)
    l = CreateObject("roSGNode", "Label")
    f = CreateObject("roSGNode", "Font")
    if bold then f.uri = "pkg:/fonts/Sora-ExtraBold.ttf" else f.uri = "pkg:/fonts/Sora-Regular.ttf"
    f.size = size
    l.font = f
    l.text = text
    l.color = color
    l.width = width
    l.wrap = true
    l.maxLines = 3
    l.translation = [0, m.y]
    m.body.appendChild(l)
    lines = 1
    if Len(text) * size * 0.55 > width then lines = 2
    if Len(text) * size * 0.55 > width * 2 then lines = 3
    m.y = m.y + Int(size * 1.3) * lines + 10
end sub

sub gap(px as Integer)
    m.y = m.y + px
end sub

sub show()
    list = slides()
    if m.index > list.Count() - 1 then m.index = list.Count() - 1
    if m.index < 0 then m.index = 0
    name = list[m.index]
    m.bg.color = tint(name)
    m.glow.color = hue(name)
    m.art.visible = false
    m.body.removeChildrenIndex(m.body.getChildCount(), 0)
    m.bars.removeChildrenIndex(m.bars.getChildCount(), 0)
    w = Int((1680 - 8 * list.Count()) / list.Count())
    for i = 0 to list.Count() - 1
        b = CreateObject("roSGNode", "Rectangle")
        b.width = w
        b.height = 6
        b.translation = [i * (w + 8), 0]
        if i <= m.index then b.color = "0xFFFFFFFF" else b.color = "0xFFFFFF40"
        m.bars.appendChild(b)
    end for
    m.y = 0
    d = m.d
    h = hue(name)
    if name = "intro"
        gap(200)
        addLine("Huefin Rewind", 40, h, true)
        addLine("Your " + d.year.ToStr(), 120, "0xF6F4FFFF", true)
        addLine("A year of pressing play. Let's look back.", 34)
        note = estimateNote()
        if note <> "" then addLine(note, 24, "0xB9B4D6FF")
        gap(40)
        addLine("Press right on the remote to begin", 24, "0xB9B4D6FF")
    else if name = "hours"
        gap(160)
        hours = Int(d.minutes / 60 + 0.5)
        addLine("You watched", 36)
        addLine(fmt(hours), 150, h, true)
        if hours = 1 then addLine("hour", 64, "0xF6F4FFFF", true) else addLine("hours", 64, "0xF6F4FFFF", true)
        addLine(fmt(d.titles) + " titles · " + fmt(d.movies) + " movies · " + fmt(d.episodes) + " episodes", 34)
        if d.percentile <> invalid and d.percentile >= 10 then addLine("That's more than " + d.percentile.ToStr() + "% of the people on this server.", 34, "0xF6F4FFFF", true)
        if d.liveMinutes >= 60 then addLine("Plus " + Int(d.liveMinutes / 60).ToStr() + " hours of Live TV.", 26, "0xB9B4D6FF")
    else if name = "months"
        b = busiestMonth()
        addLine("Your year, month by month", 34)
        addLine(monthName(b), 110, h, true)
        addLine("was your busiest month: " + Int(d.months[b] / 60).ToStr() + " hours.", 34)
        top = d.months[b]
        for i = 0 to 11
            v = d.months[i]
            bh = Int(360 * v / top)
            if bh < 6 then bh = 6
            r = CreateObject("roSGNode", "Rectangle")
            r.width = 110
            r.height = bh
            r.translation = [i * 140, m.y + 40 + 360 - bh]
            if i = b then r.color = h else r.color = "0xFFFFFF59"
            m.body.appendChild(r)
            l = CreateObject("roSGNode", "Label")
            l.text = Left(monthName(i), 1)
            l.color = "0xB9B4D6FF"
            l.width = 110
            l.horizAlign = "center"
            l.translation = [i * 140, m.y + 410]
            m.body.appendChild(l)
        end for
    else if name = "shows"
        t = d.topShows[0]
        if t.id <> invalid and t.id <> ""
            m.art.uri = imageUrl(t.id, "Backdrop", 1280)
            m.art.visible = true
        end if
        gap(60)
        addLine("Your #1 show", 34)
        addLine(t.name, 72, "0xF6F4FFFF", true, 820)
        addLine(t.count.ToStr() + " episodes · " + Int(t.minutes / 60).ToStr() + " hours", 34, h, true, 820)
        gap(30)
        for i = 1 to d.topShows.Count() - 1
            s = d.topShows[i]
            addLine((i + 1).ToStr() + "   " + s.name + "  (" + s.count.ToStr() + " ep)", 32, "0xF6F4FFFF", false, 820)
        end for
    else if name = "movies"
        gap(40)
        addLine("Your top movies", 34)
        for i = 0 to d.topMovies.Count() - 1
            mv = d.topMovies[i]
            if i < 4 and mv.id <> invalid and mv.id <> ""
                p = CreateObject("roSGNode", "Poster")
                p.uri = imageUrl(mv.id, "Primary", 400)
                p.width = 300
                p.height = 450
                p.loadDisplayMode = "scaleToZoom"
                p.translation = [i * 340, m.y + 10]
                m.body.appendChild(p)
            end if
        end for
        m.y = m.y + 490
        for i = 0 to d.topMovies.Count() - 1
            mv = d.topMovies[i]
            extra = ""
            if mv.count > 1 then extra = "  (watched " + mv.count.ToStr() + "×)"
            addLine((i + 1).ToStr() + "   " + mv.name + extra, 28)
        end for
    else if name = "genres"
        gap(160)
        addLine("You were mostly in the mood for", 34)
        addLine(d.topGenres[0].name, 110, h, true)
        others = []
        for i = 1 to d.topGenres.Count() - 1
            others.Push(d.topGenres[i].name)
        end for
        if others.Count() > 0 then addLine("Then: " + others.Join(", "), 32)
    else if name = "days"
        gap(120)
        if d.binge <> invalid
            addLine("Biggest binge", 34, h, true)
            addLine(d.binge.episodes.ToStr() + " episodes of " + d.binge.name, 64, "0xF6F4FFFF", true)
            addLine("in one day, " + pretty(d.binge.date) + ".", 34)
            gap(30)
        end if
        if d.busiestDay <> invalid
            addLine("Your biggest day", 34, "0xFFA62BFF", true)
            addLine(pretty(d.busiestDay.date), 64, "0xF6F4FFFF", true)
            addLine(Int(d.busiestDay.minutes / 60).ToStr() + " hours of watching, " + d.busiestDay.titles.ToStr() + " titles.", 34)
        end if
        if d.lateNightPercent >= 15 then
            gap(20)
            addLine(d.lateNightPercent.ToStr() + "% of your plays started after 10 pm.", 34, "0xF6F4FFFF", true)
        end if
    else if name = "little"
        gap(120)
        if d.first <> invalid
            addLine("Where it started", 34, h, true)
            addLine(d.first.name, 56, "0xF6F4FFFF", true)
            if d.first.date <> invalid then addLine("Your first watch of the year, " + pretty(d.first.date) + ".", 30, "0xB9B4D6FF") else addLine("Your first watch of the year.", 30, "0xB9B4D6FF")
            gap(24)
        end if
        if d.favoriteDevice <> invalid
            addLine("Favourite screen", 34, "0x3EF0A0FF", true)
            addLine(d.favoriteDevice, 56, "0xF6F4FFFF", true)
            gap(24)
        end if
        if d.rewatches > 0
            addLine("On repeat", 34, h, true)
            addLine(d.rewatches.ToStr() + " rewatches", 56, "0xF6F4FFFF", true)
        end if
    else if name = "persona"
        gap(200)
        addLine("Your watcher type", 34)
        addLine(d.persona.name, 110, h, true)
        addLine(d.persona.blurb, 34)
    else if name = "together"
        gap(40)
        addLine("This server's year", 34)
        addLine(fmt(d.server.hours) + " hours", 72, h, true)
        line = "watched by " + d.server.people.ToStr() + " people"
        if d.server.topShow <> invalid then line = line + ". The favourite show: " + d.server.topShow.name
        if d.server.topMovie <> invalid then line = line + "; the favourite movie: " + d.server.topMovie.name
        addLine(line + ".", 32)
        gap(20)
        if d.sharing = true
            if d.twin <> invalid
                names = []
                for each t in d.twin.titles
                    names.Push(t.name)
                end for
                addLine("Your watch twin: " + d.twin.name, 40, "0xFFE45CFF", true)
                addLine("You both watched " + names.Join(", ") + ".", 30)
                gap(16)
            end if
            if d.awards <> invalid and d.awards.Count() > 0
                addLine("Server awards", 36, "0xFFE45CFF", true)
                for each a in d.awards
                    if a.you = true then who = "You! (" + a.detail + ")" else who = a.name + " (" + a.detail + ")"
                    addLine(a.title + ": " + who, 28)
                end for
            else
                addLine("Awards show up once at least two people here share their Rewind.", 26, "0xB9B4D6FF")
            end if
        else
            addLine("Share your Rewind with the people on this server to find your watch twin and see who wins the server awards. Only people who share are named.", 30)
            addLine("Press OK to share mine.", 34, "0xF6F4FFFF", true)
        end if
    else if name = "summary"
        gap(120)
        addLine("Huefin Rewind " + d.year.ToStr(), 36, h, true)
        addLine(d.persona.name, 90, "0xFFE45CFF", true)
        addLine(fmt(Int(d.minutes / 60 + 0.5)) + " hours · " + fmt(d.movies) + " movies · " + fmt(d.episodes) + " episodes", 36)
        shows = []
        for each s in d.topShows
            shows.Push(s.name)
        end for
        if shows.Count() > 0 then addLine("Top shows: " + shows.Join(", "), 30)
        if d.topGenres.Count() > 0 then addLine("Top genre: " + d.topGenres[0].name, 30, "0x3EF0A0FF")
        gap(30)
        addLine("Open Huefin Rewind on your phone to share it as a picture.", 24, "0xB9B4D6FF")
    end if
end sub

function estimateNote() as String
    e = m.d.estimatedBefore
    if e = invalid or e = "" then return ""
    p = e.Split("-")
    if p.Count() < 3 then return ""
    if p[1].ToInt() = 1 and p[2].ToInt() = 1 then return ""
    return "Before " + pretty(e) + ", Huefin only knows the last time you played each title, so those months are estimates."
end function

sub share()
    jfPost("HuefinDJ/Rewind/Sharing", { share: "true" }, invalid, "share", "onShared")
end sub

sub onShared(e as Object)
    r = e.getData()
    if r.code >= 200 and r.code < 300
        jfGet("HuefinDJ/Rewind/" + m.year.ToStr(), invalid, "rewind", "onRefreshed")
    else
        toast("Couldn't change that right now.")
    end if
end sub

sub onRefreshed(e as Object)
    r = e.getData()
    if r.code = 200 and r.json <> invalid then m.d = r.json
    show()
    toast("Shared. You can turn it off in Huefin Rewind on the menu or in Settings.")
end sub

function onKeyEvent(key as String, press as Boolean) as Boolean
    if not press then return false
    if key = "back"
        m.top.action = { kind: "back" }
        return true
    end if
    if m.d = invalid then return true
    list = slides()
    if key = "left"
        if m.index > 0 then
            m.index = m.index - 1
            show()
        end if
        return true
    else if key = "right" or key = "play" or key = "fastforward"
        if m.index < list.Count() - 1 then
            m.index = m.index + 1
            show()
        end if
        return true
    else if key = "OK"
        if list[m.index] = "together" and m.d.sharing <> true
            share()
        else if m.index < list.Count() - 1
            m.index = m.index + 1
            show()
        end if
        return true
    end if
    return true
end function
