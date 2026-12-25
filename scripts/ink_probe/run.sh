set -euo pipefail
trap 'timeout 10 adb logcat -d -s AndroidRuntime:E InkProbe:I Flutter:E flutter:E | tail -60' EXIT
adb install "$RUNNER_TEMP/inkprobe/build/app/outputs/flutter-apk/app-debug.apk"
adb shell am start -W dev.fwnotes.inkprobe/.MainActivity
sleep 8
adb shell wm size
adb shell screenrecord --time-limit 8 --size 540x960 /sdcard/handoff.mp4 &
capture=$!
sleep 1
adb shell input stylus swipe 120 700 900 700 3600 &
gesture=$!
sleep 2
adb exec-out screencap -p > "$RUNNER_TEMP/live.png"
wait "$gesture"
sleep 1
adb exec-out screencap -p > "$RUNNER_TEMP/final.png"
wait "$capture"
adb pull /sdcard/handoff.mp4 "$RUNNER_TEMP/handoff.mp4"
adb logcat -d -s InkProbe:I | grep -E 'Flutter samples=[0-9]+, predictions=[1-9]'
python3 - <<'PY'
from PIL import Image
from os import environ
import imageio_ffmpeg as ffmpeg
for stage in ['live','final']:
    img = Image.open(environ['RUNNER_TEMP']+'/'+stage+'.png').convert('RGB')
    ys = []
    for y in range(img.height):
        r,g,b = img.getpixel((240,y))
        if (r>160 and g<90 and b<90 if stage=='live' else b>160 and r<90 and g<90):
            ys.append(y)
    print(stage,img.size,ys)
    assert ys and abs(sum(ys)/len(ys)-699.5)<1.5 and 12<=len(ys)<=16
    assert img.getpixel((300,600))[1]>200

# Check the composited frames between the first native line and the final
# Flutter image. Measure a column behind the moving tip, not the prediction.
frames=ffmpeg.read_frames(environ['RUNNER_TEMP']+'/handoff.mp4')
metadata=next(frames)
width,height=metadata['size']
states=[]
for frame in frames:
    ys=[]
    for y in range(325,375):
        pos=(y*width+120)*3
        r,g,b=frame[pos:pos+3]
        if g<125 and max(r,b)>130:
            ys.append((y,r>b))
    if not ys:
        states.append('-')
    elif abs(sum(y for y,_ in ys)/len(ys)-349.5)>1:
        states.append('!')
    else:
        states.append('R' if ys[len(ys)//2][1] else 'B')
timeline=''.join(states)
print('Screen recording',width,height,timeline)
assert 'R' in timeline and 'B' in timeline
assert set(timeline[timeline.index('R'):]) <= {'R','B'}, 'gap or displacement during transfer'
assert 'R' not in timeline[timeline.index('B'):], 'stale native ink'
PY
