#!/usr/bin/env bash
# Boots a real Jellyfin with the plugin and checks that a lighter stream keeps HDR when a Huefin app asks for it.
# Usage: hdr-test.sh <jellyfin image> <plugin zip> <version>
set -euo pipefail
IMAGE="$1"; ZIP="$2"; V="$3"
mkdir -p config/plugins/"Huefin DJ_$V" config/plugins/configurations config/config cache media/"HDR Test (2020)"
unzip -q "$ZIP" -d config/plugins/"Huefin DJ_$V"
cat > config/plugins/configurations/Jellyfin.Plugin.HuefinDJ.xml <<X
<?xml version="1.0" encoding="utf-8"?>
<PluginConfiguration><DownloadOnStartup>false</DownloadOnStartup><KeepHdr>true</KeepHdr><KeepHdrWithoutGpu>true</KeepHdrWithoutGpu><OutsideAddress>media.example.org/</OutsideAddress></PluginConfiguration>
X
chmod -R a+rwX config cache media
docker run --rm -v "$PWD/media:/media" --entrypoint /usr/lib/jellyfin-ffmpeg/ffmpeg "$IMAGE" -v error -y -f lavfi -i testsrc2=s=1280x720:r=24:d=30 -f lavfi -i sine=d=30 \
  -vf "format=yuv420p10le,setparams=color_primaries=bt2020:color_trc=smpte2084:colorspace=bt2020nc" -c:v libx265 -preset ultrafast -b:v 12M \
  -x265-params "log-level=none:hdr10=1:repeat-headers=1:strict-cbr=0:master-display=G(13250,34500)B(7500,3000)R(34000,16000)WP(15635,16450)L(10000000,1):max-cll=1000,400" \
  -color_primaries bt2020 -color_trc smpte2084 -colorspace bt2020nc -c:a aac "/media/HDR Test (2020)/HDR Test (2020).mkv"
docker run -d --name jf -p 8096:8096 -v "$PWD/config:/config" -v "$PWD/cache:/cache" -v "$PWD/media:/media" "$IMAGE" >/dev/null
for i in $(seq 1 80); do curl -s http://localhost:8096/health | grep -q Healthy && break; sleep 3; done
python3 - <<'PY'
import json, re, subprocess, time, urllib.request, urllib.parse
B='http://localhost:8096'; H='MediaBrowser Client="ci", Device="ci", DeviceId="ci", Version="1.0"'; T=''
def call(path, body=None, method=None, raw=False):
    r=urllib.request.Request(path if path.startswith('http') else B+path, method=method or ('POST' if body is not None else 'GET'),
        data=json.dumps(body).encode() if body is not None else None, headers={'Authorization':H+T,'Content-Type':'application/json'})
    d=urllib.request.urlopen(r,timeout=120).read()
    return d if raw else (json.loads(d) if d else None)
call('/Startup/Configuration',{"UICulture":"en-US","MetadataCountryCode":"US","PreferredMetadataLanguage":"en"})
try: call('/Startup/User')
except Exception: pass
call('/Startup/User',{"Name":"ci","Password":"ci-pass-123"}); call('/Startup/Complete',{})
a=call('/Users/AuthenticateByName',{"Username":"ci","Pw":"ci-pass-123"}); T=f', Token="{a["AccessToken"]}"'
assert call('/HuefinDJ/Addresses')=={"Remote":"https://media.example.org"}, call('/HuefinDJ/Addresses'); print('outside address ok')
e=call('/System/Configuration/encoding'); e['AllowHevcEncoding']=True; e['EnableTonemapping']=True; e['EnableHardwareEncoding']=True; call('/System/Configuration/encoding',e)
call('/Library/VirtualFolders?'+urllib.parse.urlencode({'name':'M','collectionType':'movies','paths':'/media','refreshLibrary':'true'}),{"LibraryOptions":{}})
for _ in range(60):
    items=call('/Items?recursive=true&includeItemTypes=Movie&fields=MediaSources&userId='+a['User']['Id'])['Items']
    if items and items[0]['MediaSources'][0].get('MediaStreams'): break
    time.sleep(2)
item=items[0]; v=[s for s in item['MediaSources'][0]['MediaStreams'] if s['Type']=='Video'][0]; print('source',v['VideoRangeType'],v.get('BitRate')); assert v['VideoRangeType']=='HDR10'
prof={"MaxStreamingBitrate":3000000,"DirectPlayProfiles":[],"TranscodingProfiles":[{"Type":"Video","Container":"mp4","Protocol":"hls","Context":"Streaming","VideoCodec":"h264,hevc","AudioCodec":"eac3,ac3,aac","MaxAudioChannels":"8","BreakOnNonKeyFrames":True,"MinSegments":1}],"CodecProfiles":[{"Type":"Video","Codec":"hevc","Conditions":[{"Condition":"EqualsAny","Property":"VideoRangeType","Value":"SDR|HDR10|HDR10Plus|HLG|DOVI|DOVIWithHDR10","IsRequired":False}]}],"SubtitleProfiles":[]}
def stream(ask):
    i=call(f'/Items/{item["Id"]}/PlaybackInfo?userId={a["User"]["Id"]}&maxStreamingBitrate=3000000',{"DeviceProfile":prof,"MaxStreamingBitrate":3000000,"EnableDirectPlay":True,"EnableDirectStream":True,"EnableTranscoding":True,"AllowVideoStreamCopy":True,"AllowAudioStreamCopy":True})
    u=i['MediaSources'][0]['TranscodingUrl']; base=B+u.rsplit('/',1)[0]+'/' if '?' not in u.rsplit('/',1)[0] else None
    base=B+u.split('?')[0].rsplit('/',1)[0]+'/'
    m=call(u+('&huefinHdr=1' if ask else ''),raw=True).decode(); print(re.sub(r'ApiKey=\w+','ApiKey=…',m))
    line=[l for l in m.splitlines() if l and not l.startswith('#')][0]
    p=call(base+line,raw=True).decode(); segs=[l for l in p.splitlines() if l and not l.startswith('#')]; init=re.search(r'URI="([^"]+)"',p).group(1)
    out=[]
    for n in (0,len(segs)-3):   # the start, then a skip ahead
        t=time.time(); d=call(base+init,raw=True)+call(base+segs[n],raw=True); open('s.mp4','wb').write(d)
        j=json.loads(subprocess.check_output(['docker','run','--rm','-v',subprocess.getoutput('pwd')+':/w','--entrypoint','/usr/lib/jellyfin-ffmpeg/ffprobe',IMAGE,'-v','error','-of','json','-show_streams','-select_streams','v','/w/s.mp4']))['streams'][0]
        r=[j['codec_name'],j.get('profile'),j['codec_tag_string'],j['pix_fmt'],j.get('color_transfer')]; print('segment',n,r,f'{time.time()-t:.1f}s'); out.append(r)
    call(f'/Videos/ActiveEncodings?deviceId=ci&playSessionId={i["PlaySessionId"]}',method='DELETE'); time.sleep(2)
    return m,out
IMAGE=subprocess.getoutput("docker inspect -f '{{.Config.Image}}' jf")
m,o=stream(True); assert 'VIDEO-RANGE=PQ' in m and 'hvc1.2.4' in m; assert all(r==['hevc','Main 10','hvc1','yuv420p10le','smpte2084'] for r in o),o
m,o=stream(False); assert 'VIDEO-RANGE=SDR' in m and all(r[0]=='h264' and r[4]!='smpte2084' for r in o),o
print('HDR kept when asked for, unchanged otherwise')
PY
