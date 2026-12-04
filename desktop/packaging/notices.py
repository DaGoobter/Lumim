#!/usr/bin/env python3
"""Writes desktop/THIRD-PARTY-NOTICES.md from src/main/resources/licenses/components.json (the list the app shows in
Settings → Open-source licences). Run from anywhere after changing the JSON: python3 desktop/packaging/notices.py"""
import json
import os

here = os.path.dirname(os.path.abspath(__file__))
desktop = os.path.dirname(here)
data = json.load(open(os.path.join(desktop, "src/main/resources/licenses/components.json"), encoding="utf-8"))


def cell(s: str) -> str:
    return s.replace("|", "\\|").replace("\n", " ")


out = [
    "# Third-party notices: Huefin for Windows",
    "",
    data["header"],
    "",
    data["intro"],
    "",
    "The app shows this list, with the full licence texts, in **Settings → About → Open-source licences**. The same",
    "texts are in the installed app folder (`app\\resources\\licenses`) and in",
    "[src/main/resources/licenses](src/main/resources/licenses). How the Huefin Engine (libmpv and FFmpeg) was built,",
    "with every library inside it and its licence, is in `app\\resources\\mpv\\LIBMPV-BUILD-INFO.txt` in the installed",
    "app, and its exact source code is attached to every Windows download as `Huefin-Engine-LGPL-sources.zip`.",
    "",
    "| Part | Version | Licence | Copyright | Project | Source / notes |",
    "|---|---|---|---|---|---|",
]
for c in data["components"]:
    notes = " ".join(x for x in [("Source: " + c["source"]) if c.get("source") else "", c.get("note", "")] if x)
    out.append(f"| {cell(c['name'])} | {cell(c['version'])} | {cell(c['license'])} | {cell(c['copyright'])} | {c['url']} | {cell(notes)} |")
out += ["", "Licence texts: " + ", ".join(sorted({f"[{t}](src/main/resources/licenses/{t})" for c in data["components"] for t in c.get("texts", [])})), ""]
open(os.path.join(desktop, "THIRD-PARTY-NOTICES.md"), "w", encoding="utf-8").write("\n".join(out))
print("wrote", os.path.join(desktop, "THIRD-PARTY-NOTICES.md"))
