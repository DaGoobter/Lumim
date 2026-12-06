#!/usr/bin/env python3
"""
Proves the Linux Huefin Engine that ships is LGPL, by asking the built libraries themselves:

  * every FFmpeg library's own *_license() must say "LGPL ..." and avutil_configuration() must not contain
    --enable-gpl or --enable-nonfree;
  * libmpv's "mpv-configuration" property must contain -Dgpl=false (and libmpv must load from its own folder,
    which also proves every library it needs is either in that folder or belongs to the computer);
  * no library that is GPL-only (x264, x265, rubberband, libpostproc, ...) is inside.

Usage: verify-libmpv-linux.py <folder with the .so files>. Appends the evidence to LIBMPV-BUILD-INFO.txt there.
Exits 1 if anything fails.
"""
import ctypes
import glob
import os
import re
import sys

folder = os.path.abspath(sys.argv[1])
lines, problems = [], []


def say(s=""):
    print(s)
    lines.append(s)


say("Licence check (verify-libmpv-linux.py, asking the built libraries themselves):")

for path in sorted(glob.glob(os.path.join(folder, "*.so.*"))):
    name = os.path.basename(path)
    m = re.match(r"^lib(avcodec|avformat|avutil|avfilter|avdevice|swresample|swscale|postproc)\.so\.\d+$", name)
    if not m:
        continue
    lib = ctypes.CDLL(path)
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

mpv = ctypes.CDLL(os.path.join(folder, "libmpv.so.2"))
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


conf = prop("mpv-configuration") or ""
say(f"  libmpv {prop('mpv-version')}: mpv-configuration = \"{conf}\"")
if "-Dgpl=false" not in conf:
    problems.append("libmpv was not built with -Dgpl=false")
mpv.mpv_terminate_destroy(h)

gpl_only = re.compile(r"^lib(x264|x265|xvidcore|rubberband|postproc|vidstab|cdio|dvdread|dvdnav|frei0r|zimg-gpl)", re.I)
for path in sorted(glob.glob(os.path.join(folder, "*.so*"))):
    if gpl_only.match(os.path.basename(path)):
        problems.append(f"{os.path.basename(path)} is GPL-only")

say("Other libraries and their licences (libs.tsv):")
tsv = os.path.join(folder, "libs.tsv")
for row in open(tsv).read().splitlines():
    say("  " + row.replace("\t", "  "))

with open(os.path.join(folder, "LIBMPV-BUILD-INFO.txt"), "a") as out:
    out.write("\n" + "\n".join(lines) + "\n")

if problems:
    print("\nNOT OK:\n  " + "\n  ".join(problems))
    sys.exit(1)
print("\nOK: the Huefin Engine for Linux is LGPL.")
