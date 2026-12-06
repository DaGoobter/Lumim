#!/usr/bin/env python3
"""Makes store-mock.js from the webOS test server (webos/tools/mock-server.js) for Store screenshots: every title,
studio, channel, album and person is invented, and pictures are PNGs drawn by make_art.py (no real films or brands)."""
import re, sys
src, out = sys.argv[1], sys.argv[2]
s = open(src).read()

def sub(old, new, count=0):
    global s
    if old not in s: raise SystemExit("not found: " + old[:70])
    s = s.replace(old, new) if count == 0 else s.replace(old, new, count)

sub("['WALL·E', 'La La Land', 'The Godfather', 'Dune', 'Soul', 'Interstellar', 'Princess Mononoke', 'Oppenheimer', 'Godzilla Minus One', 'Aladdin', 'Whiplash', 'Zootopia']",
    "['The Lantern Keeper', 'Northbound', 'Salt and Static', 'Glass Orchard', 'The Midnight Cartographer', 'Ember Valley', 'The Quiet Engine', 'Paper Comets', 'Low Tide', 'Velvet Signal', 'Hollow Pines', 'Kite Season']")
sub("'A test movie for the LG app. ' + n + ' fills this space with a few lines of overview so the layout can be checked on a 1080p screen.'",
    "['A lighthouse keeper on a forgotten island finds the lamp still answers someone out at sea.', 'Two estranged sisters drive the length of the country to scatter a song, not ashes.', 'A late-night radio host starts receiving calls from a town that flooded forty years ago.', 'Every spring, one tree in the orchard grows glass apples. This year, it grows a door.'][k % 4]")
sub("'Bluey'", "'Harbor Lights'")
sub("Name: 'Bluey'", "Name: 'Harbor Lights'") if "Name: 'Bluey'" in s else None
s = s.replace("SeriesName: 'Bluey'", "SeriesName: 'Harbor Lights'")
sub("'A test show with two seasons.'", "'A small fishing town, one winter, and the families who keep its lights on.'")
sub("'Episode ' + e + ' title'", "['First Light', 'The Long Swell', 'Fog Bell', 'Ice on the Rigging', 'Shore Leave', 'Low Water', 'The Breakwater', 'Gull Rock', 'Night Ferry', 'Pilot Boat', 'Lanterns', 'Homeport'][(s - 1) * 6 + e - 1]")
sub("'Episode overview.'", "'The harbor wakes up to a storm warning, and nobody agrees on what to do about the old boat.'")
sub("[['Pixar', 'st1'], ['Walt Disney Pictures', 'st2'], ['Warner Bros. Pictures', 'st3'], ['A24', 'st4']]",
    "[['Northlight Studios', 'st1'], ['Copperleaf Films', 'st2'], ['Lumen Pictures', 'st3'], ['Tidewater', 'st4']]")
sub("[{ Name: 'Netflix', Id: 'st9' }]", "[{ Name: 'Harborview Network', Id: 'st9' }]")
for a, b in [("KXAS NBC", "Channel 4 News"), ("WFAA ABC", "Metro 8"), ("KDFW FOX", "City 11"), ("PBS Kids", "Kids Club"), ("Cartoon Network", "Classic Cinema")]:
    s = s.replace(a, b)
s = s.replace("'Blue Album'", "'Blue Hour'").replace("'The Testers'", "'The Night Swimmers'")
sub("['Opening', 'Second Song', 'Middle Eight', 'Closing Time']", "['Undertow', 'Porch Light', 'Slow Satellites', 'Blue Hour']")
s = s.replace("'Movie Night'", "'Friday Movie Night'").replace("'Road Trip'", "'Long Drive'")
s = s.replace("'Trae'", "'Jamie'").replace("Bugshouse", "Sam")
s = s.replace("'Test Server'", "'Home'")
for a, b in [("Paddington in Peru", "The Copper Kettle"), ("Severance", "Field Notes"), ("Wicked", "Starling")]:
    s = s.replace(a, b)

# Desktop asks for Items/<id>?userId=... for an item's page.
sub("    if ((m = /^Users\\/u1\\/Items\\/(\\w+)$/.exec(p))) {",
    "    if ((m = /^Items\\/(\\w+)$/.exec(p)) && byId(m[1])) return json(byId(m[1]));\n    if ((m = /^Users\\/u1\\/Items\\/(\\w+)$/.exec(p))) {")
# Pictures: PNGs from make_art.py (ART folder), named <id>_<type>.png.
NEW_IMG = ("    if ((m = /^Items\\/(\\w+)\\/Images\\/(\\w+)/.exec(p))) {\n"
           "      const f = path.join(process.env.ART || 'art', m[1] + '_' + m[2] + '.png');\n"
           "      if (!fs.existsSync(f)) { res.writeHead(404); return res.end(); }\n"
           "      res.writeHead(200, { 'Content-Type': 'image/png' }); return fs.createReadStream(f).pipe(res);\n    }\n")
s = re.sub(r"    if \(\(m = /\^Items\\/\(\\w\+\)\\/Images\\/\(\\w\+\)/\.exec\(p\)\)\) \{.*?\n    \}\n", lambda _: NEW_IMG, s, flags=re.S)
assert "image/png' }); return fs.createReadStream(f)" in s, "image handler not replaced"
s = s.replace("json({ error: 'not mocked: ' + p }, 404);", "console.log('NOT MOCKED ' + req.method + ' ' + p); json({ error: 'not mocked: ' + p }, 404);")
# --dump lists every item so make_art.py can draw its pictures.
sub("function svg(text, w, h, hue) {",
    "if (process.argv.includes('--dump')) { console.log(JSON.stringify(all.concat(views).map(i => ({ Id: i.Id, Name: i.Name, Type: i.Type, Logo: !!(i.ImageTags && i.ImageTags.Logo) })))); process.exit(0); }\nfunction svg(text, w, h, hue) {", 1)
for bad in ["Bluey", "Pixar", "Disney", "Netflix", "Godfather", "Dune", "NBC", "Trae", "Wicked", "Paddington"]:
    if bad in s: raise SystemExit("still mentions " + bad)
open(out, "w").write(s)
print("wrote", out)
