#!/usr/bin/env python3
"""
Sets up TestFlight sharing for Huefin through the App Store Connect API:
fills in Test Information, makes the "Family & Friends" group with a public link,
adds the newest iPhone and Apple TV builds and sends them to Apple's beta review.

The repo is public, so this never prints contact details or the public link.
Needs ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_PATH; optional CONTACT_PHONE, CONTACT_EMAIL.
"""
import json
import os
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

import jwt

API = "https://api.appstoreconnect.apple.com/v1"
GROUP = "Family & Friends"
DESCRIPTION = ("Huefin is a player for your own Jellyfin media server: movies, shows and music "
               "from your home library, on iPhone, iPad and Apple TV.")
NOTES = ("Huefin needs a Jellyfin server. For review, use the public Jellyfin demo server: "
         "enter the server address https://demo.jellyfin.org/stable, username \"demo\", "
         "and leave the password blank.")
FEEDBACK = "Please report anything slow or broken with the Feedback button in Settings."


def whats_new(words):
    """TestFlight's "What to Test": the newest CHANGELOG lines for these apps (scripts/changelog.py --notes)."""
    import subprocess
    try:
        notes = subprocess.run([sys.executable, os.path.join(os.path.dirname(os.path.abspath(__file__)), "changelog.py"),
                                "--notes", words, "12"], capture_output=True, text=True, check=True).stdout.strip()
    except (OSError, subprocess.CalledProcessError):
        notes = ""
    if not notes:
        return "Browse your library, play movies, shows and music. " + FEEDBACK
    return ("Newest changes:\n" + notes)[:3900 - len(FEEDBACK)] + "\n\n" + FEEDBACK


def token():
    now = int(time.time())
    return jwt.encode({"iss": os.environ["ASC_ISSUER_ID"].strip(), "iat": now, "exp": now + 1000,
                       "aud": "appstoreconnect-v1"}, open(os.environ["ASC_KEY_PATH"]).read(),
                      algorithm="ES256", headers={"kid": os.environ["ASC_KEY_ID"].strip(), "typ": "JWT"})


def api(method, path, body=None, ok=()):
    req = urllib.request.Request(API + path, method=method,
                                 data=json.dumps(body).encode() if body is not None else None,
                                 headers={"Authorization": "Bearer " + token(), "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req) as r:
            raw = r.read()
            return json.loads(raw) if raw else {}
    except urllib.error.HTTPError as e:
        text = e.read().decode()
        if e.code in ok:
            return {"_status": e.code, "_text": text}
        # error details describe fields, not their values
        print(f"App Store Connect {method} {path.split('?')[0]} -> {e.code}: {text[:1200]}", file=sys.stderr)
        raise


def main():
    app = api("GET", "/apps?filter[bundleId]=com.huefin.app")["data"]
    app = [a for a in app if a["attributes"]["bundleId"] == "com.huefin.app"][0]
    app_id = app["id"]
    print("App found:", app["attributes"]["name"])
    vers = api("GET", f"/apps/{app_id}/appStoreVersions?limit=10")["data"]
    print("Platforms on the app record:", sorted({v["attributes"]["platform"] for v in vers}))
    pre = api("GET", f"/apps/{app_id}/preReleaseVersions?limit=20")["data"]
    print("TestFlight versions:", [(v["attributes"]["platform"], v["attributes"]["version"]) for v in pre])

    # who to list as the contact: the account holder, unless details are already filled in
    holder = {}
    try:
        users = api("GET", "/users?limit=50")["data"]
        holder = next((u["attributes"] for u in users if "ACCOUNT_HOLDER" in u["attributes"].get("roles", [])),
                      users[0]["attributes"] if users else {})
    except urllib.error.HTTPError:
        pass

    detail = api("GET", f"/apps/{app_id}/betaAppReviewDetail")["data"]
    have = detail["attributes"]
    phone = os.environ.get("CONTACT_PHONE", "").strip() or have.get("contactPhone") or ""
    email = (os.environ.get("CONTACT_EMAIL", "").strip() or have.get("contactEmail")
             or holder.get("username") or "")
    first = have.get("contactFirstName") or holder.get("firstName") or "Michael"
    last = have.get("contactLastName") or holder.get("lastName") or "Gunter"
    missing = [n for n, v in (("phone number", phone), ("email", email)) if not v]
    if missing:
        print("::error::Apple needs a contact " + " and ".join(missing) + " for beta review. Run again with it filled in.")
        sys.exit(2)

    api("PATCH", f"/betaAppReviewDetails/{detail['id']}", {"data": {"type": "betaAppReviewDetails", "id": detail["id"], "attributes": {
        "contactFirstName": first, "contactLastName": last, "contactPhone": phone, "contactEmail": email,
        "demoAccountRequired": True, "demoAccountName": "demo", "demoAccountPassword": "demo", "notes": NOTES}}})
    print("Beta review contact and sign-in details saved.")

    locs = api("GET", f"/apps/{app_id}/betaAppLocalizations")["data"]
    en = next((l for l in locs if l["attributes"]["locale"] == "en-US"), None)
    attrs = {"description": DESCRIPTION, "feedbackEmail": email}
    if en:
        api("PATCH", f"/betaAppLocalizations/{en['id']}", {"data": {"type": "betaAppLocalizations", "id": en["id"], "attributes": attrs}})
    else:
        api("POST", "/betaAppLocalizations", {"data": {"type": "betaAppLocalizations", "attributes": dict(attrs, locale="en-US"),
                                                        "relationships": {"app": {"data": {"type": "apps", "id": app_id}}}}})
    print("Test Information description and feedback email saved.")

    groups = api("GET", f"/apps/{app_id}/betaGroups?limit=50")["data"]
    group = next((g for g in groups if g["attributes"]["name"] == GROUP), None)
    if not group:
        group = api("POST", "/betaGroups", {"data": {"type": "betaGroups", "attributes": {
            "name": GROUP, "publicLinkEnabled": True, "publicLinkLimitEnabled": False, "feedbackEnabled": True},
            "relationships": {"app": {"data": {"type": "apps", "id": app_id}}}}})["data"]
        print(f'Group "{GROUP}" created with a public link.')
    elif not group["attributes"].get("publicLinkEnabled"):
        api("PATCH", f"/betaGroups/{group['id']}", {"data": {"type": "betaGroups", "id": group["id"],
                                                             "attributes": {"publicLinkEnabled": True, "publicLinkLimitEnabled": False}}})
        print(f'Public link turned on for "{GROUP}".')
    else:
        print(f'Group "{GROUP}" already exists with a public link.')

    builds = api("GET", f"/builds?filter[app]={app_id}&sort=-uploadedDate&limit=30&include=preReleaseVersion")
    platform_of = {p["id"]: p["attributes"]["platform"] for p in builds.get("included", []) if p["type"] == "preReleaseVersions"}
    newest = {}
    for b in builds["data"]:
        pv = (b.get("relationships", {}).get("preReleaseVersion", {}).get("data") or {}).get("id")
        plat = platform_of.get(pv)
        if plat and plat not in newest and b["attributes"]["processingState"] == "VALID" and not b["attributes"].get("expired"):
            newest[plat] = b
    for b in builds["data"]:
        pv = (b.get("relationships", {}).get("preReleaseVersion", {}).get("data") or {}).get("id")
        print("  build", b["attributes"]["version"], platform_of.get(pv), b["attributes"]["processingState"])
    if not newest:
        print("::error::No finished builds yet. Apple may still be processing them; try again in a few minutes.")
        sys.exit(3)

    for plat, b in newest.items():
        label = {"IOS": "iPhone/iPad", "TV_OS": "Apple TV"}.get(plat, plat)
        words = {"IOS": "iPhone,iPad,Server", "TV_OS": "Apple TV,Server"}.get(plat, "Server")
        bid = b["id"]
        bl = api("GET", f"/builds/{bid}/betaBuildLocalizations")["data"]
        if bl:
            api("PATCH", f"/betaBuildLocalizations/{bl[0]['id']}", {"data": {"type": "betaBuildLocalizations", "id": bl[0]["id"], "attributes": {"whatsNew": whats_new(words)}}})
        else:
            api("POST", "/betaBuildLocalizations", {"data": {"type": "betaBuildLocalizations", "attributes": {"locale": "en-US", "whatsNew": whats_new(words)},
                                                              "relationships": {"build": {"data": {"type": "builds", "id": bid}}}}})
        api("POST", f"/betaGroups/{group['id']}/relationships/builds", {"data": [{"type": "builds", "id": bid}]}, ok=(409,))
        r = api("POST", "/betaAppReviewSubmissions", {"data": {"type": "betaAppReviewSubmissions",
                                                               "relationships": {"build": {"data": {"type": "builds", "id": bid}}}}}, ok=(409, 422))
        state = api("GET", f"/builds/{bid}/buildBetaDetail")["data"]["attributes"].get("externalBuildState")
        note = "" if "_status" not in r else " (was already submitted)"
        print(f"{label} build {b['attributes']['version']}: added to {GROUP}, beta review state {state}{note}")

    print("Done. The public link is in App Store Connect → TestFlight → Family & Friends, and starts working once Apple approves the build.")


if __name__ == "__main__":
    main()
