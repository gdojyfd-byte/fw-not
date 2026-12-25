set -euo pipefail
python3 -m pip install --quiet Pillow
sudo chmod a+rw /dev/kvm
export PATH="$ANDROID_HOME/emulator:$ANDROID_HOME/platform-tools:$ANDROID_HOME/cmdline-tools/latest/bin:$PATH"
image="system-images;android-$API;google_apis;x86_64"
sdkmanager "emulator" "$image" >/dev/null
echo no | avdmanager create avd -n ink -k "$image" --device pixel_2
emulator @ink -no-window -no-audio -no-boot-anim -no-snapshot -gpu swiftshader_indirect -camera-back none >"$RUNNER_TEMP/emulator.log" 2>&1 &
trap 'adb logcat -d -s AndroidRuntime:E InkProbe:I Flutter:E flutter:E | tail -60; tail -20 "$RUNNER_TEMP/emulator.log"; adb emu kill || true' EXIT
timeout 180 adb wait-for-device
for i in {1..90}; do
  if adb shell getprop sys.boot_completed | grep -q 1; then break; fi
  sleep 2
done
adb shell input keyevent 82
adb install "$RUNNER_TEMP/inkprobe/build/app/outputs/flutter-apk/app-debug.apk"
adb shell am start -W dev.fwnotes.inkprobe/.MainActivity
sleep 8
adb shell wm size
adb shell input stylus swipe 120 700 900 700 3600 &
gesture=$!
sleep 2
adb exec-out screencap -p > "$RUNNER_TEMP/live.png"
wait "$gesture"
sleep 1
adb exec-out screencap -p > "$RUNNER_TEMP/final.png"
adb logcat -d -s InkProbe:I | grep -E 'Flutter samples=[0-9]+, predictions=[1-9]'
python3 - <<'PY'
from PIL import Image
from os import environ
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
PY
