"""Drives Huefin with a TV remote's buttons only, and takes pictures. Fails if a text box traps the remote."""
import os, re, subprocess, sys, time
import xml.etree.ElementTree as ET
os.makedirs('shots', exist_ok=True); n = 0
def adb(*a): return subprocess.run(['adb', *a], capture_output=True)
def sh(c): return adb('shell', c).stdout.decode(errors='replace')
def key(*ks, wait=.5):
    for k in ks: sh(f'input keyevent KEYCODE_{k}'); time.sleep(wait)
def shot(name):
    global n; n += 1; open(f'shots/{n:02d}-{name}.png', 'wb').write(adb('exec-out', 'screencap', '-p').stdout)
def nodes():
    for _ in range(4):
        sh('uiautomator dump /sdcard/u.xml'); x = adb('exec-out', 'cat', '/sdcard/u.xml').stdout
        try: return list(ET.fromstring(x).iter('node'))
        except ET.ParseError: time.sleep(1)
    return []
def box(e): return list(map(int, re.findall(r'\d+', e.get('bounds'))))
def focused(): return next((e for e in nodes() if e.get('focused') == 'true'), None)
def where():
    e = focused(); return None if e is None else (e.get('class'), tuple(box(e)))
def keyboard(): return 'mInputShown=true' in sh('dumpsys input_method')
def boxes(): return [e for e in nodes() if e.get('class') == 'android.widget.EditText']
def onto(test, way='DPAD_DOWN', most=25):
    for _ in range(most):
        e = focused()
        if e is not None and test(e): return True
        key(way)
    return False
def says(e, t): return any(t.lower() in ((c.get('text') or '') + (c.get('content-desc') or '')).lower() for c in e.iter('node'))
bad = []
sh('wm size 1920x1080; wm density 320; settings put global window_animation_scale 0; settings put secure show_ime_with_hard_keyboard 1')
adb('install', '-r', 'tv.apk'); sh('am start -n com.huefin.app/.MainActivity'); time.sleep(12); shot('sign-in')
def fill(i, text):
    y = box(boxes()[i])
    if not onto(lambda e: e.get('class') == 'android.widget.EditText' and abs(box(e)[1] - y[1]) < 8, most=12): bad.append(f'could not reach sign-in box {i}'); return
    if keyboard(): bad.append(f'keyboard came up just by moving onto sign-in box {i}')
    key('DPAD_CENTER', wait=1.5)
    if not keyboard(): bad.append(f'Select did not open the keyboard on box {i}')
    if i == 0: shot('typing')
    sh('input keyevent --longpress KEYCODE_DEL'); sh(f"input text '{text}'"); time.sleep(.6)
    key('BACK', wait=1)
key('DPAD_DOWN')
fill(0, 'http://10.0.2.2:8096'); fill(1, 'tv'); fill(2, 'tv-pass-1'); shot('filled')
onto(lambda e: says(e, 'Sign in'), most=6); key('DPAD_CENTER', wait=12); shot('home')
key('DPAD_DOWN', 'DPAD_DOWN', wait=1); shot('home-down')
def tab(name):
    e = next((e for e in nodes() if says(e, name) and e.get('clickable') == 'true' and box(e)[0] < 260), None)
    if e is None: bad.append(f'no {name} in the side menu'); return
    b = box(e); sh(f'input tap {(b[0]+b[2])//2} {(b[1]+b[3])//2}'); time.sleep(4)
tab('Library'); shot('library'); key('DPAD_RIGHT', 'DPAD_DOWN', wait=.8); shot('library-remote')
e = next((e for e in nodes() if says(e, 'Movies') and e.get('clickable') == 'true' and box(e)[0] > 200 and box(e)[3]-box(e)[1] > 150), None)
if e is not None:
    b = box(e); sh(f'input tap {(b[0]+b[2])//2} {(b[1]+b[3])//2}'); time.sleep(5); shot('movies'); key('DPAD_DOWN', 'DPAD_DOWN', wait=.8); shot('movies-remote')
    key('DPAD_CENTER', wait=5); shot('movie')
    key('BACK', wait=1)
tab('Search'); shot('search')
# Settings, by its round button in the top right; then walk straight down through everything.
tab('Home'); sh('input swipe 960 300 960 1000 200'); time.sleep(1); sh('input swipe 960 300 960 1000 200'); time.sleep(3)
e = max((e for e in nodes() if e.get('clickable') == 'true' and box(e)[1] < 200), key=lambda e: box(e)[2], default=None)
if e is not None: b = box(e); sh(f'input tap {(b[0]+b[2])//2} {(b[1]+b[3])//2}')
time.sleep(4); shot('settings')
passed = 0; still = 0; last = None
for i in range(70):
    key('DPAD_DOWN', wait=.35); w = where()
    if keyboard(): bad.append(f'keyboard came up while moving through Settings (step {i})'); shot('trapped'); break
    still = still + 1 if w == last else 0; last = w
    f = focused()
    if f is not None and f.get('class') == 'android.widget.EditText': passed += 1; shot('settings-box')
    if i in (8, 20, 35): shot(f'settings-{i}')
    if still > 6: break
shot('settings-end')
print('text boxes passed in Settings:', passed, '| steps', i)
if not passed: bad.append('never met a text box in Settings, so that part is unproven')
if last and last[0] == 'android.widget.EditText': bad.append('stopped on a text box in Settings')
print(sh('logcat -d -s AndroidRuntime:E')[-1500:])
print('\n'.join('PROBLEM: ' + b for b in bad) or 'All good'); sys.exit(1 if bad else 0)
