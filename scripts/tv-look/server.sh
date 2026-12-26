#!/usr/bin/env bash
# A throwaway Jellyfin with 12 made-up movies (plain coloured posters). User tv / tv-pass-1.
set -euo pipefail
sudo apt-get install -y -qq ffmpeg imagemagick >/dev/null
mkdir -p jf/config jf/cache jf/movies
i=0
for t in "Copper Lighthouse" "Midnight Orchard" "The Paper Comet" "Saltwater Kings" "Velvet Harbor" "Nine Quiet Rivers" "Glass Meadow" "The Long Lantern" "Ember and Pine" "Sundial City" "Winter Parade" "Echo Station"; do
  d="jf/movies/$t (20$((10+i)))"; mkdir -p "$d"; h=$((i*30))
  convert -size 600x900 "gradient:hsl($h,70%,55%)-hsl($(((h+60)%360)),70%,18%)" -gravity center -fill white -pointsize 64 -size 520x caption:"$t" -composite "$d/poster.jpg" 2>/dev/null || convert -size 600x900 "gradient:hsl($h,70%,55%)-hsl($(((h+60)%360)),70%,18%)" "$d/poster.jpg"
  convert -size 1920x1080 "gradient:hsl($h,60%,50%)-hsl($(((h+90)%360)),60%,15%)" "$d/backdrop.jpg"
  echo "<movie><title>$t</title><year>20$((10+i))</year><plot>A made-up story used to check how Huefin looks on a television, long enough to wrap onto a second line.</plot><mpaa>PG</mpaa><rating>7.$((i%10))</rating><studio>Studio $((i%4+1))</studio><lockdata>true</lockdata></movie>" > "$d/movie.nfo"
  ffmpeg -v error -y -f lavfi -i "testsrc2=s=1280x720:r=24:d=600" -f lavfi -i sine=d=600 -c:v libx264 -preset ultrafast -b:v 300k -c:a aac -shortest "$d/$t.mkv" </dev/null &
  i=$((i+1)); [ $((i%4)) = 0 ] && wait
done
wait; chmod -R a+rwX jf
docker run -d --name jf -p 8096:8096 -v "$PWD/jf/config:/config" -v "$PWD/jf/cache:/cache" -v "$PWD/jf/movies:/movies" jellyfin/jellyfin:latest >/dev/null
for _ in $(seq 1 60); do curl -s http://localhost:8096/health | grep -q Healthy && break; sleep 3; done
python3 - <<'PY'
import json,time,urllib.request,urllib.parse
H='MediaBrowser Client="ci", Device="ci", DeviceId="ci", Version="1.0"'; T=''
def call(p,b=None):
    r=urllib.request.Request('http://localhost:8096'+p,method='POST' if b is not None else 'GET',data=json.dumps(b).encode() if b is not None else None,headers={'Authorization':H+T,'Content-Type':'application/json'})
    d=urllib.request.urlopen(r,timeout=60).read(); return json.loads(d) if d else None
call('/Startup/Configuration',{"UICulture":"en-US","MetadataCountryCode":"US","PreferredMetadataLanguage":"en"})
try: call('/Startup/User')
except Exception: pass
call('/Startup/User',{"Name":"tv","Password":"tv-pass-1"}); call('/Startup/Complete',{})
a=call('/Users/AuthenticateByName',{"Username":"tv","Pw":"tv-pass-1"}); T=f', Token="{a["AccessToken"]}"'
call('/Library/VirtualFolders?'+urllib.parse.urlencode({'name':'Movies','collectionType':'movies','paths':'/movies','refreshLibrary':'true'}),{"LibraryOptions":{"EnableInternetProviders":False}})
for i in range(100):
    if i%15==14: call('/Library/Refresh',{})   # now and then the first scan starts before the folder is known
    n=call('/Items?recursive=true&includeItemTypes=Movie')['TotalRecordCount']
    if n>=12: break
    time.sleep(3)
print('movies',n); time.sleep(10)
PY
