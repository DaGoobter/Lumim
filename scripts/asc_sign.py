#!/usr/bin/env python3
"""
Signing for TestFlight builds, done directly through the App Store Connect API (no Xcode "cloud signing").

  asc_sign.py setup <ios|tvos> <workdir>   creates a distribution certificate (key made here, never leaves the
                                            build machine), makes sure the app's IDs exist, and creates App Store
                                            provisioning profiles; writes <workdir>/signing.json
  asc_sign.py cleanup <workdir>             revokes the certificate made by setup (builds already uploaded are
                                            unaffected: Apple re-signs everything it distributes)

Needs ASC_KEY_ID, ASC_ISSUER_ID and the key file at $ASC_KEY_PATH.
"""
import base64
import json
import os
import subprocess
import sys
import time
import urllib.error
import urllib.request

import jwt  # pip install pyjwt cryptography

API = "https://api.appstoreconnect.apple.com/v1"
APP_ID = "com.huefin.app"
EXTENSIONS = {"ios": ["com.huefin.app.activity"], "tvos": ["com.huefin.app.topshelf"]}


def token():
    key = open(os.environ["ASC_KEY_PATH"]).read()
    now = int(time.time())
    return jwt.encode({"iss": os.environ["ASC_ISSUER_ID"].strip(), "iat": now, "exp": now + 1000, "aud": "appstoreconnect-v1"},
                      key, algorithm="ES256", headers={"kid": os.environ["ASC_KEY_ID"].strip(), "typ": "JWT"})


def api(method, path, body=None):
    req = urllib.request.Request(API + path, method=method, data=json.dumps(body).encode() if body is not None else None,
                                 headers={"Authorization": "Bearer " + token(), "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req) as r:
            raw = r.read()
            return json.loads(raw) if raw else {}
    except urllib.error.HTTPError as e:
        print(f"App Store Connect {method} {path} -> {e.code}: {e.read().decode()[:1500]}", file=sys.stderr)
        raise


def run(*cmd):
    subprocess.run(cmd, check=True)


def bundle_id(identifier, name):
    found = api("GET", f"/bundleIds?filter[identifier]={identifier}&limit=20")["data"]
    exact = [b for b in found if b["attributes"]["identifier"] == identifier]
    if exact:
        return exact[0]["id"]
    print(f"Registering app ID {identifier}")
    made = api("POST", "/bundleIds", {"data": {"type": "bundleIds",
                                               "attributes": {"identifier": identifier, "name": name, "platform": "IOS"}}})
    return made["data"]["id"]


def setup(platform, work):
    os.makedirs(work, exist_ok=True)
    key, csr = os.path.join(work, "dist.key"), os.path.join(work, "dist.csr")
    run("openssl", "genrsa", "-out", key, "2048")
    run("openssl", "req", "-new", "-key", key, "-out", csr, "-subj", "/CN=Huefin CI/O=Huefin/C=US")
    csr_text = open(csr).read()
    cert = api("POST", "/certificates", {"data": {"type": "certificates",
                                                   "attributes": {"certificateType": "DISTRIBUTION", "csrContent": csr_text}}})["data"]
    cert_id = cert["id"]
    json.dump({"certificate": cert_id}, open(os.path.join(work, "cert.json"), "w"))
    der = os.path.join(work, "dist.cer")
    open(der, "wb").write(base64.b64decode(cert["attributes"]["certificateContent"]))
    pem = os.path.join(work, "dist.pem")
    run("openssl", "x509", "-inform", "DER", "-in", der, "-out", pem)
    p12 = os.path.join(work, "dist.p12")
    run("openssl", "pkcs12", "-export", "-inkey", key, "-in", pem, "-out", p12, "-passout", "pass:huefin")
    os.remove(key)

    profile_type = "IOS_APP_STORE" if platform == "ios" else "TVOS_APP_STORE"
    dirs = [os.path.expanduser("~/Library/MobileDevice/Provisioning Profiles"),
            os.path.expanduser("~/Library/Developer/Xcode/UserData/Provisioning Profiles")]
    for d in dirs:
        os.makedirs(d, exist_ok=True)
    profiles = {}
    for ident in [APP_ID] + EXTENSIONS[platform]:
        bid = bundle_id(ident, "Huefin " + ident.split(".")[-1])
        name = f"Huefin CI {ident} {profile_type}"
        # Tidy away last build's profile. Apple sometimes refuses that (401/409); a fresh, uniquely named profile
        # works just as well, so a refusal must not stop the build.
        leftover = False
        for old in api("GET", f"/profiles?filter[name]={urllib.request.quote(name)}&limit=50")["data"]:
            try:
                api("DELETE", f"/profiles/{old['id']}")
            except urllib.error.HTTPError:
                leftover = True
        if leftover:
            name = f"{name} {int(time.time())}"
        prof = api("POST", "/profiles", {"data": {"type": "profiles", "attributes": {"name": name, "profileType": profile_type},
                                                  "relationships": {"bundleId": {"data": {"type": "bundleIds", "id": bid}},
                                                                    "certificates": {"data": [{"type": "certificates", "id": cert_id}]}}}})["data"]
        content = base64.b64decode(prof["attributes"]["profileContent"])
        for d in dirs:
            open(os.path.join(d, prof["attributes"]["uuid"] + ".mobileprovision"), "wb").write(content)
        profiles[ident] = name
        print(f"Profile ready: {name}")
    json.dump({"certificate": cert_id, "p12": p12, "profiles": profiles}, open(os.path.join(work, "signing.json"), "w"), indent=2)


def cleanup(work):
    path = os.path.join(work, "cert.json")
    if not os.path.exists(path):
        return
    cert_id = json.load(open(path))["certificate"]
    try:
        api("DELETE", f"/certificates/{cert_id}")
        print("Build certificate revoked.")
    except urllib.error.HTTPError:
        print("Couldn't revoke the build certificate (it may already be gone).")


if __name__ == "__main__":
    if sys.argv[1] == "setup":
        setup(sys.argv[2], sys.argv[3])
    elif sys.argv[1] == "cleanup":
        cleanup(sys.argv[2])
