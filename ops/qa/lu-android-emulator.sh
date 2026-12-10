#!/usr/bin/env bash
set -euo pipefail
if [[ "${GITHUB_ACTIONS:-}" != true || ! -c /dev/kvm ]]; then
  echo 'Android integration requires the GitHub Linux runner with KVM, never a physical device.' >&2
  exit 2
fi
sudo chmod a+rw /dev/kvm
sdkmanager="$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager"
avdmanager="$ANDROID_HOME/cmdline-tools/latest/bin/avdmanager"
emulator="$ANDROID_HOME/emulator/emulator"
image='system-images;android-34;google_apis;x86_64'
"$sdkmanager" 'emulator' 'platform-tools' "$image" >/dev/null
# Both SDK tools must agree on AVD home; runner defaults can differ.
export ANDROID_USER_HOME="$RUNNER_TEMP/lu-android"
export ANDROID_EMULATOR_HOME="$ANDROID_USER_HOME"
export ANDROID_AVD_HOME="$ANDROID_USER_HOME/avd"
mkdir -p "$ANDROID_AVD_HOME"
printf 'no\n' | "$avdmanager" create avd --force --name lu_ci --package "$image" \
  --path "$ANDROID_AVD_HOME/lu_ci.avd"
test -f "$ANDROID_AVD_HOME/lu_ci.avd/config.ini"
printf 'avd.ini.encoding=UTF-8\npath=%s\ntarget=android-34\n' \
  "$ANDROID_AVD_HOME/lu_ci.avd" >"$ANDROID_AVD_HOME/lu_ci.ini"
"$emulator" -list-avds | grep -Fx lu_ci
nohup "$emulator" -avd lu_ci -port 5554 -no-window -no-snapshot \
  -no-audio -no-boot-anim -gpu swiftshader_indirect \
  >"$RUNNER_TEMP/lu-emulator.log" 2>&1 &
for attempt in $(seq 1 90); do
  if [[ $(adb -s emulator-5554 shell getprop sys.boot_completed 2>/dev/null | tr -d '\r') == 1 ]]; then
    adb -s emulator-5554 shell input keyevent 82
    adb -s emulator-5554 shell settings put global window_animation_scale 0
    adb -s emulator-5554 shell settings put global transition_animation_scale 0
    adb -s emulator-5554 shell settings put global animator_duration_scale 0
    exit 0
  fi
  sleep 2
done
tail -n 40 "$RUNNER_TEMP/lu-emulator.log" >&2 || true
echo 'The disposable Android emulator did not boot.' >&2
exit 1
