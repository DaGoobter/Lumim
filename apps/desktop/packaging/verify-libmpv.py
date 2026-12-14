#!/usr/bin/env python3
"""
Proves the Huefin Engine that ships is LGPL, by asking the built libraries themselves (Windows only):

  * every FFmpeg DLL's own *_license() function must say "LGPL ..." and avutil_configuration() must not contain
    --enable-gpl or --enable-nonfree;
  * libmpv's "mpv-configuration" property must contain -Dgpl=false;
  * every other DLL's MSYS2 package licence (dlls.tsv from build-libmpv.sh) must allow closed-source use
    (no GPL unless it's one choice of several, or comes with a linking exception).

Usage: verify-libmpv.py <folder with the DLLs>. Appends the evidence to LIBMPV-BUILD-INFO.txt there.
Exits 1 if anything fails.
"""
import ctypes
import glob
import os
import re
import sys

folder = os.path.abspath(sys.argv[1])
os.add_dll_directory(folder)
os.environ["PATH"] = folder + os.pathsep + os.environ.get("PATH", "")
lines, problems = [], []


def say(s=""):
    print(s)
    lines.append(s)


say("Licence check (verify-libmpv.py, asking the built DLLs themselves):")

# FFmpeg
for dll in sorted(glob.glob(os.path.join(folder, "*.dll"))):
    name = os.path.basename(dll)
    m = re.match(r"^(avcodec|avformat|avutil|avfilter|avdevice|swresample|swscale|postproc)-\d+\.dll$", name)
    if not m:
        continue
    lib = ctypes.CDLL(dll)
    f = getattr(lib, m.group(1) + "_license")
    f.restype = ctypes.c_char_p
    lic = f().decode()
    say(f"  {name}: {m.group(1)}_license() = \"{lic}\"")
    if not lic.startswith("LGPL"):
        problems.append(f"{name} is {lic}")
    if m.group(1) == "postproc":
        problems.append("libpostproc is GPL-only")
    if m.group(1) == "avutil":
        c = getattr(lib, "avutil_configuration")
        c.restype = ctypes.c_char_p
        conf = c().decode()
        say(f"  avutil_configuration() = \"{conf}\"")
        if "--enable-gpl" in conf.split() or "--enable-nonfree" in conf.split():
            problems.append("FFmpeg configured with --enable-gpl or --enable-nonfree")

# mpv
mpv = ctypes.CDLL(os.path.join(folder, "libmpv-2.dll"))
mpv.mpv_create.restype = ctypes.c_void_p
mpv.mpv_initialize.argtypes = [ctypes.c_void_p]
mpv.mpv_set_option_string.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_char_p]
mpv.mpv_get_property_string.argtypes = [ctypes.c_void_p, ctypes.c_char_p]
mpv.mpv_get_property_string.restype = ctypes.c_void_p
mpv.mpv_free.argtypes = [ctypes.c_void_p]
mpv.mpv_terminate_destroy.argtypes = [ctypes.c_void_p]
h = mpv.mpv_create()
for k, v in (("vo", "null"), ("ao", "null"), ("terminal", "no")):
    mpv.mpv_set_option_string(h, k.encode(), v.encode())
if mpv.mpv_initialize(h) < 0:
    problems.append("libmpv didn't start")


def prop(name):
    p = mpv.mpv_get_property_string(h, name.encode())
    if not p:
        return None
    s = ctypes.string_at(p).decode("utf-8", "replace")
    mpv.mpv_free(p)
    return s


ver, ff, conf = prop("mpv-version"), prop("ffmpeg-version"), prop("mpv-configuration") or ""
say(f"  libmpv mpv-version = \"{ver}\", ffmpeg-version = \"{ff}\"")
say(f"  libmpv mpv-configuration = \"{conf}\"")
if "-Dgpl=false" not in conf.split():
    problems.append("libmpv was not built with -Dgpl=false")
mpv.mpv_terminate_destroy(h)


# Every other DLL, by its MSYS2 package's licence.
def allowed(expr: str) -> bool:
    expr = expr.replace("spdx:", "").strip()
    if not expr:
        return False
    for part in re.split(r"\s+AND\s+|\s{2,}", expr):        # every AND part (or listed licence) must be fine
        part = part.strip("() ")
        if not part:
            continue
        choices = re.split(r"\s+OR\s+", part)              # any one OR choice is enough
        if not any(("GPL" not in c) or ("LGPL" in c) or ("exception" in c.lower()) for c in choices):
            return False
    return True


# Where an MSYS2 package's licence field also covers programs or docs that don't ship, the DLL's own licence:
DLL_LICENCE = {
    "libiconv-2.dll": "LGPL-2.1-or-later",    # GPL-3 covers only the iconv program and docs
    "libintl-8.dll": "LGPL-2.1-or-later",     # libintl; GPL-3 covers only gettext's programs
    "liblcms2-2.dll": "MIT",                  # the core library; GPL-3 covers only the separate fast-float plugin
    "liblzma-5.dll": "0BSD",                  # liblzma; LGPL/GPL cover only xz's command-line tools and scripts
}
for dll in glob.glob(os.path.join(folder, "*.dll")):
    if "fast_float" in os.path.basename(dll).lower():
        problems.append(f"{os.path.basename(dll)} is the GPL-3 lcms2 fast-float plugin")

say("  DLLs and licences:")
for row in open(os.path.join(folder, "dlls.tsv"), encoding="utf-8"):
    dll, pkg, ver, lic, url = (row.rstrip("\n").split("\t") + [""] * 5)[:5]
    own = DLL_LICENCE.get(dll)
    ok = allowed(own or lic)
    say(f"    {dll}  {pkg} {ver}  [{lic}]" + (f" -> this DLL: {own}" if own else "") + f"  {'ok' if ok else 'NOT OK'}")
    if not ok:
        problems.append(f"{dll} ({pkg}) is licensed {lic}")

# Every DLL must be in the app's licence list (src/main/resources/licenses/components.json). A new one appears when
# MSYS2's packages change; add it to the list (and here) after checking its licence.
LISTED = {
    "avcodec", "avdevice", "avfilter", "avformat", "avutil", "swresample", "swscale", "libmpv", "libass", "libbrotlicommon",
    "libbrotlidec", "libbz2", "libdav1d", "libdovi", "libexpat", "libfontconfig", "libfreetype", "libfribidi", "libgcc_s_seh",
    "libglib", "libgraphite2", "libharfbuzz", "libiconv", "libintl", "libjpeg", "liblcms2", "liblzma", "libpcre2",
    "libplacebo", "libpng16", "libshaderc_shared", "libspirv-cross-c-shared", "libstdc++", "libuchardet", "libunibreak",
    "libwinpthread", "libz", "zlib1",
}
for dll in sorted(glob.glob(os.path.join(folder, "*.dll"))):
    stem = re.sub(r"(-\d+(\.\d+)*)*\.dll$", "", os.path.basename(dll), flags=re.I)
    if stem not in LISTED:
        problems.append(f"{os.path.basename(dll)} is new: check its licence and add it to the open-source licences list")

say()
say("RESULT: " + ("NOT OK: " + "; ".join(problems) if problems else "OK, LGPL. FFmpeg and libmpv report LGPL builds; no GPL-only library ships."))
with open(os.path.join(folder, "LIBMPV-BUILD-INFO.txt"), "a", encoding="utf-8") as f:
    f.write("\n" + "\n".join(lines) + "\n")
sys.exit(1 if problems else 0)
