#!/bin/bash
# Makes small synthetic clips that mimic every kind of file in the library, for the engine tests.
# Names starting with "native_" must play in the native engine; "any_" may fall back to mpv.
# Usage: scripts/make-test-clips.sh <output folder>
set -u
out="${1:?output folder}"; mkdir -p "$out"; cd "$out"
V="-f lavfi -i testsrc2=size=1280x720:rate=24000/1001:duration=8"
V4K="-f lavfi -i testsrc2=size=3840x2160:rate=24:duration=4"
A="-f lavfi -i sine=frequency=440:sample_rate=48000:duration=8"
SRT="$out/_subs.srt"; printf '1\n00:00:01,000 --> 00:00:03,000\nHello\n\n2\n00:00:04,000 --> 00:00:06,000\nWorld\n' > "$SRT"
ASS="$out/_subs.ass"; ffmpeg -v error -y -i "$SRT" "$ASS"
mk() { local name="$1"; shift; if ffmpeg -nostdin -v error -y "$@" "$name"; then echo "made $name"; else echo "SKIPPED $name (encoder missing)"; rm -f "$name"; fi; }
X264="-c:v libx264 -preset ultrafast -pix_fmt yuv420p -g 48"
X265="-c:v libx265 -preset ultrafast -pix_fmt yuv420p -x265-params log-level=error:keyint=48"
X265_10="-c:v libx265 -preset ultrafast -pix_fmt yuv420p10le -x265-params log-level=error:keyint=48"
HDR="-color_primaries bt2020 -color_trc smpte2084 -colorspace bt2020nc"

mk native_mp4_h264_avc1_aac.mp4        $V $A $X264 -c:a aac -tag:v avc1
mk native_mp4_h264_avc3_aac.mp4        $V $A $X264 -x264-params repeat-headers=1 -c:a aac -tag:v avc3
mk native_mp4_hevc_hvc1_ac3.mp4        $V $A $X265 -c:a ac3 -tag:v hvc1
mk native_mp4_hevc_hev1_eac3.mp4       $V $A $X265 -x265-params log-level=error:keyint=48:repeat-headers=1 -c:a eac3 -tag:v hev1
mk native_mp4_hevc10_hdr10_hev1.mp4    $V4K -f lavfi -i sine=duration=4 $X265_10 $HDR -c:a aac -tag:v hev1
mk native_mkv_hevc10_srt_ass.mkv       $V $A -i "$SRT" -i "$ASS" -map 0 -map 1 -map 2 -map 3 $X265_10 -c:a aac -c:s copy
mk native_mkv_hevc10_hdr10_4k.mkv      $V4K -f lavfi -i sine=duration=4 $X265_10 $HDR -c:a eac3
mk native_mkv_h264_multiaudio.mkv      $V $A $A $A $A -map 0 -map 1 -map 2 -map 3 -map 4 $X264 -c:a:0 aac -c:a:1 ac3 -c:a:2 libopus -c:a:3 flac
mk any_mkv_h264_interlaced.mkv         $V $A -c:v libx264 -preset ultrafast -pix_fmt yuv420p -flags +ildct+ilme -x264-params tff=1 -c:a aac
mk native_mkv_h264_truehd.mkv          $V $A $X264 -c:a truehd -strict -2
mk native_mkv_h264_dts.mkv             $V $A $X264 -c:a dca -strict -2
mk native_mov_h264_pcm.mov             $V $A $X264 -c:a pcm_s24le
mk native_mkv_hevc_offset_audio.mkv    $V -itsoffset 0.2 $A $X265 -c:a aac
mk any_mkv_h264_10bit.mkv              $V $A -c:v libx264 -preset ultrafast -pix_fmt yuv420p10le -c:a aac
mk any_avi_mpeg4_mp3.avi               $V $A -c:v mpeg4 -q:v 5 -c:a libmp3lame
mk any_webm_vp9_opus.webm              $V $A -c:v libvpx-vp9 -deadline realtime -cpu-used 8 -c:a libopus
mk any_mkv_av1_opus.mkv                $V $A -c:v libsvtav1 -preset 12 -c:a libopus
mk any_ts_mpeg2_ac3.ts                 $V $A -c:v mpeg2video -c:a ac3

# ---- Torture pack: the hard cases from real libraries ----
# Cut short: the header promises 8 s, the file stops about 60% in (an interrupted copy). Must end, not hang.
mk _full_for_truncate.mkv $V $A $X264 -c:a aac
if [ -f _full_for_truncate.mkv ]; then
  size=$(wc -c < _full_for_truncate.mkv); head -c $(( size * 6 / 10 )) _full_for_truncate.mkv > native_mkv_h264_truncated.mkv
  rm -f _full_for_truncate.mkv; echo "made native_mkv_h264_truncated.mkv"
fi
# DVD-shaped: 720x480 stored, shown 16:9 (pixel aspect 32:27), the main target for Huefin Sharp.
mk native_mkv_h264_sd_anamorphic.mkv   -f lavfi -i testsrc2=size=720x480:rate=30000/1001:duration=4 -f lavfi -i sine=duration=4 $X264 -vf setsar=32/27 -c:a ac3
V60="-f lavfi -i testsrc2=size=1920x1080:rate=60:duration=6"
mk native_mp4_h264_1080p60.mp4         $V60 -f lavfi -i sine=duration=6 $X264 -g 120 -c:a aac -tag:v avc1
mk native_mkv_hevc10_4k60.mkv          -f lavfi -i testsrc2=size=3840x2160:rate=60:duration=3 -f lavfi -i sine=duration=3 $X265_10 $HDR -c:a eac3
# Long, open GOPs with deep B-frame pyramids (UHD Blu-ray style).
mk native_mkv_hevc10_opengop_b8.mkv    $V $A -c:v libx265 -preset ultrafast -pix_fmt yuv420p10le -x265-params log-level=error:keyint=240:open-gop=1:bframes=8 -c:a aac
# Many tracks like big multi-language WEB-DLs: 11 audio + 39 subtitle tracks in one MP4.
maps=""; ins=""; for i in $(seq 1 11); do ins="$ins -f lavfi -i sine=frequency=$((300+i*40)):sample_rate=48000:duration=8"; done
sins=""; for i in $(seq 1 39); do sins="$sins -i $SRT"; done
args="$V $ins $sins -map 0:v"; for i in $(seq 1 11); do args="$args -map $i:a"; done; for i in $(seq 12 50); do args="$args -map $i:s"; done
mk native_mp4_hevc_11audio_39subs.mp4  $args $X265 -c:a eac3 -b:a 192k -c:s mov_text -tag:v hvc1
# Odd MP4 layouts: fragmented, index at the end, start offset (edit list).
mk native_mp4_h264_fragmented.mp4      $V $A $X264 -c:a aac -movflags frag_keyframe+empty_moov+default_base_moof
mk native_mp4_h264_moov_at_end.mp4     $V $A $X264 -c:a aac
mk native_mp4_h264_editlist.mp4        -ss 0.5 $V $A $X264 -c:a aac -output_ts_offset 0.4
# 7.1 lossless sound and multichannel PCM.
mk native_mkv_h264_truehd71.mkv        $V -f lavfi -i "sine=duration=8,aformat=channel_layouts=7.1" $X264 -c:a truehd -strict -2
mk native_mkv_h264_pcm71.mkv           $V -f lavfi -i "sine=duration=8,aformat=channel_layouts=7.1" $X264 -c:a pcm_s24le
# Anime-style styled subtitles with the font attached to the file.
FONT=$(ls /System/Library/Fonts/Supplemental/*.ttf 2>/dev/null | head -1)
if [ -n "$FONT" ]; then
  mk native_mkv_hevc10_ass_fonts.mkv   $V $A -i "$ASS" -map 0 -map 1 -map 2 $X265_10 -c:a aac -c:s ass -attach "$FONT" -metadata:s:t mimetype=application/x-truetype-font
fi
# Dolby Vision: profile 8.1 (HDR10-compatible) and profile 5, made with dovi_tool + MP4Box when available.
if command -v dovi_tool >/dev/null && command -v MP4Box >/dev/null; then
  ffmpeg -nostdin -v error -y $V4K $X265_10 $HDR -an -f hevc base.hevc
  for prof in 81 5; do
    printf '{"cm_version":"V40","profile":"%s","length":96,"level6":{"max_display_mastering_luminance":1000,"min_display_mastering_luminance":1,"max_content_light_level":1000,"max_frame_average_light_level":400}}' \
      "$([ $prof = 81 ] && echo 8.1 || echo 5)" > gen$prof.json
    if dovi_tool generate -j gen$prof.json -o rpu$prof.bin >/dev/null 2>&1 && dovi_tool inject-rpu -i base.hevc --rpu-in rpu$prof.bin -o dv$prof.hevc >/dev/null 2>&1; then
      p=$([ $prof = 81 ] && echo 8.1 || echo 5)
      # Profile 8.1 plays on any HEVC decoder (the HDR10 base); profile 5 needs a Dolby Vision decoder (real devices).
      f=$([ $prof = 81 ] && echo native_mp4_dv_p81.mp4 || echo any_mp4_dv_p5.mp4)
      if MP4Box -quiet -add "dv$prof.hevc:dvp=$p:fps=24" -new "$f" >/dev/null 2>&1; then echo "made $f"; else echo "SKIPPED $f"; fi
    else echo "SKIPPED dv profile $prof (dovi_tool)"; fi
  done
  rm -f base.hevc dv*.hevc rpu*.bin gen*.json
else echo "SKIPPED Dolby Vision clips (dovi_tool / MP4Box not installed)"; fi

rm -f "$SRT" "$ASS"
ls -la
