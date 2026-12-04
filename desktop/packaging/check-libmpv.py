#!/usr/bin/env python3
"""
Checks that a libmpv DLL is licensed LGPL (no GPL-only or non-free parts) by reading what the DLL says about itself:

  * FFmpeg embeds the exact `./configure` line it was built with (avutil_configuration()) and its licence
    (avutil_license(): "LGPL version 2.1 or later", "LGPL version 3 or later", "GPL version 2 or later", ...).
    A GPL FFmpeg always has --enable-gpl in that line; a non-free one --enable-nonfree.
  * mpv embeds its list of enabled features; a GPL mpv build lists the feature "gpl".

Usage: check-libmpv.py <dll> [--report FILE] [--source TEXT] [--no-gate]
Prints the evidence, writes it to --report, and exits 1 if anything GPL or non-free is found (unless --no-gate).
"""
import hashlib
import re
import struct
import sys

args = sys.argv[1:]
gate = "--no-gate" not in args
args = [a for a in args if a != "--no-gate"]
dll = args[0]
report_path = None
source = ""
if "--report" in args:
    report_path = args[args.index("--report") + 1]
if "--source" in args:
    source = args[args.index("--source") + 1]

data = open(dll, "rb").read()
out = []
problems = []


def say(line=""):
    print(line)
    out.append(line)


# PE machine type: must be x64.
try:
    pe = struct.unpack_from("<I", data, 0x3C)[0]
    machine = struct.unpack_from("<H", data, pe + 4)[0] if data[pe:pe + 4] == b"PE\0\0" else 0
except struct.error:
    machine = 0
say(f"File: {dll}")
if source:
    say(f"Source: {source}")
say(f"Size: {len(data)} bytes, SHA-256 {hashlib.sha256(data).hexdigest()}")
say(f"Machine: {'x86-64' if machine == 0x8664 else hex(machine)}")
if machine != 0x8664:
    problems.append("not a 64-bit x86 DLL")

strings = [s.decode("ascii") for s in re.findall(rb"[\x20-\x7e]{6,}", data)]
uniq = list(dict.fromkeys(strings))

# mpv version and FFmpeg version.
for s in uniq:
    if re.match(r"^mpv (v?\d|git-)", s) or re.match(r"^mpv v?\d+\.\d+", s):
        say(f"mpv version string: {s}")
        break
for s in uniq:
    if s.startswith("Copyright") and "mpv" in s:
        say(f"mpv copyright: {s}")
        break
for s in uniq:
    if re.match(r"^Lav[ufc]\d+\.\d+\.\d+$", s):
        say(f"FFmpeg library ident: {s}")

# FFmpeg configure lines (one per libav* library; normally all the same).
conf = [s for s in uniq if s.startswith("--") and ("--enable-" in s or "--disable-" in s or "--prefix" in s or "--arch" in s) and len(s) > 40]
if not conf:
    problems.append("no FFmpeg configure line found, can't verify FFmpeg's licence")
for c in conf:
    say(f"FFmpeg configure: {c}")
    flags = c.split()
    if "--enable-gpl" in flags:
        problems.append("FFmpeg was built with --enable-gpl (GPL)")
    if "--enable-nonfree" in flags:
        problems.append("FFmpeg was built with --enable-nonfree (not redistributable)")
    if "--enable-version3" in flags:
        say("  note: --enable-version3: FFmpeg is LGPL version 3 (still fine for a closed app)")

lic = [s for s in uniq if re.match(r"^(lib\w+ license: )?(L?GPL version [23](\.1)? or later|nonfree and unredistributable)$", s)]
for s in sorted(set(lic)):
    say(f"FFmpeg licence string: {s}")
    if not re.sub(r"^lib\w+ license: ", "", s).startswith("LGPL"):
        problems.append(f"FFmpeg says: {s}")
if not lic:
    problems.append("no FFmpeg licence string found")

# mpv's feature list: a long string of space-separated lowercase words that names well-known features.
feats = [s for s in uniq if len(s.split()) >= 12 and all(re.match(r"^[a-z0-9][a-z0-9_+.-]*$", w) for w in s.split())
         and ({"libass", "lavfi", "d3d11", "libplacebo", "ffmpeg", "libmpv", "win32-threads", "wasapi"} & set(s.split()))]
if not feats:
    problems.append("no mpv feature list found, can't verify mpv's licence")
for f in feats:
    words = set(f.split())
    say(f"mpv features: {f}")
    if "gpl" in words:
        problems.append("mpv was built with the gpl option (GPL)")
    for gpl_only in ("rubberband", "dvdnav", "cdda", "dvbin", "libsmbclient", "vapoursynth"):
        if gpl_only in words:
            say(f"  note: feature '{gpl_only}' is enabled (check its licence)")
            if gpl_only in ("rubberband", "dvdnav", "cdda", "libsmbclient"):
                problems.append(f"mpv includes '{gpl_only}', which is GPL")
mesonconf = [s for s in uniq if "-Dgpl" in s or "-Dlibmpv" in s]
for m in mesonconf:
    say(f"mpv build options: {m}")

# Libraries we can recognise by their own strings (for the licence list).
known = {
    "libplacebo": rb"libplacebo", "libass": rb"libass", "FreeType": rb"FreeType", "HarfBuzz": rb"HarfBuzz|harfbuzz",
    "FriBidi": rb"[Ff]ri[Bb]idi", "dav1d": rb"dav1d", "Little CMS": rb"Little CMS|lcms2", "shaderc": rb"shaderc",
    "SPIRV-Cross": rb"SPIRV-Cross|spirv_cross", "glslang": rb"glslang", "Vulkan": rb"vkCreateInstance", "zimg": rb"zimg",
    "libbluray": rb"libbluray", "libdvdnav": rb"dvdnav", "libdvdread": rb"dvdread", "libcdio": rb"libcdio|cdio_",
    "libarchive": rb"libarchive", "uchardet": rb"uchardet", "LuaJIT": rb"LuaJIT", "Lua": rb"Lua 5\.\d",
    "rubberband": rb"[Rr]ubber[Bb]and", "libjpeg": rb"libjpeg|JPEG library", "libpng": rb"libpng", "zlib": rb"inflate \d|deflate \d",
    "libxml2": rb"libxml2|xmlParse", "libiconv": rb"libiconv", "OpenSSL": rb"OpenSSL \d", "GnuTLS": rb"GnuTLS|gnutls_",
    "mbedTLS": rb"mbedtls|mbed TLS", "libsrt": rb"libsrt|SRT_", "libssh": rb"libssh", "libzvbi": rb"zvbi",
    "libbs2b": rb"bs2b", "libmysofa": rb"mysofa", "libopenmpt": rb"openmpt", "libmodplug": rb"modplug",
    "libaom": rb"AOMedia Project AV1|aom_codec", "libvpx": rb"WebM Project VP[89]|vpx_codec", "libsoxr": rb"soxr",
    "libspeex": rb"[Ss]peex", "libvorbis": rb"Xiph.Org libVorbis|vorbis_", "libopus": rb"libopus \d|opus_decoder",
    "LAME": rb"LAME\d|lame_", "x264": rb"x264_encoder", "x265": rb"x265_encoder", "Xvid": rb"xvid_", "SDL2": rb"SDL_Init",
    "VapourSynth": rb"VapourSynth", "MuJS": rb"mujs|MuJS", "brotli": rb"[Bb]rotli", "libwebp": rb"WebPDecode|libwebp",
    "AMF": rb"AMFInit|AMF_", "NVIDIA headers": rb"nvcuvid|cuInit", "oneVPL/MFX": rb"MFXInit|libvpl", "libsixel": rb"sixel",
    "libjxl": rb"JxlDecoder", "libxxhash": rb"XXH3", "libunibreak": rb"unibreak", "fontconfig": rb"FcInit|fontconfig",
    "libdovi": rb"dovi_", "libsamplerate": rb"src_simple|libsamplerate", "SPIRV-Tools": rb"spvtools|SPIRV-Tools",
    "libgme": rb"gme_", "libsnappy": rb"snappy", "libbz2": rb"bzip2|BZ2_", "liblzma": rb"lzma_", "libudfread": rb"udfread",
}
found = []
scan = data
for c in conf + feats + mesonconf:   # don't count the configure line / feature list as the library itself
    scan = scan.replace(c.encode("ascii"), b"")
for name, pat in known.items():
    n = len(re.findall(pat, scan))
    if n:
        found.append(f"{name} ({n})")
say("Recognised libraries (string hits): " + ", ".join(found))

# DLLs it needs at run time (import table names).
imports = sorted(set(s.lower() for s in uniq if re.match(r"^[A-Za-z0-9_.+-]+\.dll$", s, re.I)))
say("DLL names inside: " + ", ".join(imports))

say()
if problems:
    say("RESULT: NOT OK -> " + "; ".join(problems))
else:
    say("RESULT: OK, LGPL: FFmpeg built without --enable-gpl/--enable-nonfree and says it is LGPL; mpv built without gpl.")

if report_path:
    open(report_path, "w", encoding="utf-8").write("\n".join(out) + "\n")
sys.exit(1 if (problems and gate) else 0)
