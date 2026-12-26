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
print(sh('wm size; wm density')); sh('settings put system accelerometer_rotation 0; settings put system user_rotation 0; settings put global window_animation_scale 0; settings put global policy_control immersive.full=*; settings put secure show_ime_with_hard_keyboard 1')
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
def mid(e): b = box(e); return (b[0]+b[2])/2, (b[1]+b[3])/2
def goto(find, what, most=40):
    """Walks the remote to a thing on screen, one arrow at a time."""
    tried = {}
    for _ in range(most):
        all_ = nodes(); f = next((e for e in all_ if e.get('focused') == 'true'), None); t = next((e for e in all_ if find(e)), None)
        if t is None: bad.append(f'{what} is not on screen'); return False
        if f is None: key('DPAD_DOWN'); continue
        fb, tb = box(f), box(t); (fx, fy), (tx, ty) = mid(f), mid(t)
        if fb[0]-4 <= tx <= fb[2]+4 and fb[1]-4 <= ty <= fb[3]+4 and (fb[2]-fb[0]) <= (tb[2]-tb[0])*1.6: return True
        dx, dy = tx-fx, ty-fy
        ways = [('DPAD_RIGHT' if dx > 0 else 'DPAD_LEFT'), ('DPAD_DOWN' if dy > 0 else 'DPAD_UP')]
        if abs(dy) > abs(dx): ways.reverse()
        # an arrow that led nowhere from this spot isn't tried again
        for w in ways + ['DPAD_LEFT', 'DPAD_UP', 'DPAD_DOWN', 'DPAD_RIGHT']:
            if tried.get((tuple(fb), w), 0) < 1: break
        tried[(tuple(fb), w)] = 1; key(w, wait=.45)
    bad.append(f'could not reach {what} with the remote'); shot('lost-' + re.sub(r'\W+', '-', what)); return False
def side(name): return lambda e: e.get('clickable') == 'true' and says(e, name) and box(e)[2] < 330
def tab(name):
    if goto(side(name), f'{name} in the side menu'): key('DPAD_CENTER', wait=4)
tab('Library'); shot('library')
if goto(lambda e: e.get('clickable') == 'true' and says(e, 'Movies') and box(e)[0] > 200 and box(e)[3]-box(e)[1] > 150, 'the Movies library'):
    shot('library-remote'); key('DPAD_CENTER', wait=5); shot('movies')
    if goto(lambda e: e.get('clickable') == 'true' and says(e, 'Copper Lighthouse'), 'a movie'):
        shot('movies-remote'); key('DPAD_CENTER', wait=5); shot('movie')
        # Watch the start of a 10-minute film, skip ahead, leave: the page must offer to carry on from there.
        if goto(lambda e: e.get('clickable') == 'true' and says(e, 'Play') and not says(e, 'Play On'), 'Play'):
            key('DPAD_CENTER', wait=12); shot('player'); time.sleep(6)
            key('DPAD_CENTER', wait=1); shot('player-controls')
            key('DPAD_CENTER', wait=1); time.sleep(50); shot('player-later')   # that first press paused it
            for _ in range(3):
                key('BACK', wait=2)
                if any(says(e, 'Resume') or says(e, 'Copper Lighthouse') for e in nodes()) and 'PlayerActivity' not in sh('dumpsys activity activities | grep -m1 -i resumedactivity'): break
            time.sleep(4); shot('movie-after')
            if not any(says(e, 'Resume') for e in nodes()): bad.append('the movie page does not offer Resume after watching')
            elif goto(lambda e: e.get('clickable') == 'true' and says(e, 'Resume'), 'Resume'):
                key('DPAD_CENTER', wait=8); key('DPAD_CENTER', wait=1); shot('resumed'); key('BACK', wait=2)
                if 'PlayerActivity' in sh('dumpsys activity activities | grep -m1 -i resumedactivity'): key('BACK', wait=3)
tab('Search'); shot('search')
tab('Home'); key('DPAD_RIGHT', *['DPAD_UP']*4); shot('home-after')
goto(lambda e: e.get('clickable') == 'true' and says(e, 'Account and settings') or (e.get('clickable') == 'true' and box(e)[1] < 170 and box(e)[0] > 1500), 'the account button')
key('DPAD_CENTER', wait=4); shot('settings')
f = focused()
if f is None or box(f)[2] < 200: bad.append('opening Settings left the remote on the side menu')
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
