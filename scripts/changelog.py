#!/usr/bin/env python3
"""Writes CHANGELOG.md from the git history: every change to Huefin, newest first, grouped by day,
with the version number each app built from that change shows (the same number scripts/version.sh gives).

Run it from anywhere in the repo:  python3 scripts/changelog.py
Release notes for one app (the newest changes that mention it, or "All apps"):
    python3 scripts/changelog.py --notes Roku 15
The "Changelog" GitHub workflow runs it after every push to main, so the file stays up to date by itself.
Its own commits start with "Changelog: update" and don't count towards the version number.
"""
import datetime
import os
import subprocess
import sys

BOT_PREFIX = "Changelog: update"


def git(*args):
    return subprocess.run(["git", *args], check=True, capture_output=True, text=True).stdout


def version_at(commit):
    """The same answer scripts/version.sh gives when run at this commit."""
    try:
        base = git("show", f"{commit}:VERSION").strip()
    except subprocess.CalledProcessError:
        return None
    last = git("log", "-1", "--format=%H", commit, "--", "VERSION").strip()
    n = 0
    if last:
        n = int(git("rev-list", "--count", f"{last}..{commit}").strip() or 0)
        n -= int(git("rev-list", "--count", f"--grep=^{BOT_PREFIX}", f"{last}..{commit}").strip() or 0)
    head, _, tail = base.rpartition(".")
    return f"{head}.{int(tail) + n}"


def main():
    root = git("rev-parse", "--show-toplevel").strip()
    os.chdir(root)
    log = git("log", "--first-parent", "--no-merges", "--format=%H%x1f%cI%x1f%s")
    by_day = {}
    order = []
    for line in log.splitlines():
        sha, when, subject = line.split("\x1f", 2)
        if subject.startswith(BOT_PREFIX):
            continue
        day = datetime.datetime.fromisoformat(when).date()
        if day not in by_day:
            by_day[day] = []
            order.append(day)
        by_day[day].append((version_at(sha), subject.strip(), sha[:7]))

    out = [
        "# Huefin changelog",
        "",
        "Every change to Huefin, newest first. The number in front of each change is the version that",
        "the apps built from it show (Settings → About). An app on that version or newer has the change.",
        "",
        "This file updates itself after every change is pushed to main (see scripts/changelog.py).",
        "",
    ]
    for day in order:
        out.append(f"## {day.strftime('%B')} {day.day}, {day.year}")
        out.append("")
        for version, subject, short in by_day[day]:
            label = f"**{version}**" if version else f"`{short}`"
            out.append(f"- {label} {subject}")
        out.append("")
    text = "\n".join(out)
    if len(sys.argv) > 1 and sys.argv[1] == "--notes":
        words = [w.strip().lower() for w in sys.argv[2].split(",")]
        limit = int(sys.argv[3]) if len(sys.argv) > 3 else 15
        picked = []
        for day in order:
            for version, subject, short in by_day[day]:
                app = subject.split(":", 1)[0].lower() if ":" in subject else ""
                if "all apps" in app or any(w in app for w in words):
                    picked.append(f"- {version or short} ({day.strftime('%b')} {day.day}) {subject}")
        print("\n".join(picked[:limit]))
        return
    path = sys.argv[1] if len(sys.argv) > 1 else "CHANGELOG.md"
    with open(path, "w", encoding="utf-8") as f:
        f.write(text)


if __name__ == "__main__":
    main()
