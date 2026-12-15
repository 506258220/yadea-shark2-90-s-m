#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
app="$stage/Payload/SharkOS.app"
mkdir -p "$stage/Payload"
swift SharkOS/Icon.swift "$stage"
python3 SharkOS/prepare.py "$stage"
sdk=iphoneos
destination='generic/platform=iOS'
optimization=-O
if [[ "${1:-}" == simulator ]]; then
  sdk=iphonesimulator
  destination='generic/platform=iOS Simulator'
  optimization=-Onone
fi
if ! xcodebuild -quiet -project "$stage/project/TDSCarKit.xcodeproj" -scheme TDSCarKit \
    -configuration Release -sdk "$sdk" -destination "$destination" \
    -derivedDataPath "$stage/build" CODE_SIGNING_ALLOWED=NO ARCHS=arm64 SWIFT_OPTIMIZATION_LEVEL="$optimization" build \
    > "$stage/build.log" 2>&1; then
  grep -i -E 'error:|undefined symbol|not found' "$stage/build.log" | head -50 || true
  tail -25 "$stage/build.log" | cut -c1-300
  exit 1
fi
ditto "$stage/build/Build/Products/Release-$sdk/SharkOS.app" "$app"
cp Examples/VehiclePresets/yadea.shark2-6-960x368.cwprofile "$app/Shark2.cwprofile"
test -x "$app/SharkOS"
test ! -d "$app/PlugIns"
test -z "$(find "$app" \( -iname '*.x963' -o -iname '*.p7b' -o -iname '*.cer' \) -print)"
plutil -lint "$app/Info.plist"
if [[ "$sdk" == iphonesimulator ]]; then
  codesign -s - --force "$app"
  device="$(xcrun simctl list devices available -j | python3 -c 'import json,sys; print(next(d["udid"] for k,v in json.load(sys.stdin)["devices"].items() if "iOS" in k for d in v if d["name"].startswith("iPhone")))')"
  xcrun simctl bootstatus "$device" -b
  sleep 10
  xcrun simctl install "$device" "$app"
  container="$(xcrun simctl get_app_container "$device" com.sharkos.rider.dash6 data)"
  diagnose() {
    tail -n 50 "$stage/stderr.txt" || true
    find "$HOME/Library/Logs/DiagnosticReports" -name 'SharkOS*.ips' -exec head -c 3000 {} \; || true
  }
  trap diagnose ERR
  launch="$(xcrun simctl launch --stderr="$stage/stderr.txt" "$device" com.sharkos.rider.dash6 -route-preview)"
  pid="$(echo "$launch" | awk '{print $NF}')"
  for n in {1..80}; do
    sleep 1
    kill -0 "$pid"
    if [[ -s "$container/Documents/Navigation.png" ]]; then break; fi
  done
  xcrun simctl io "$device" screenshot SharkOS-simulator.png
  test "$(cat "$container/Documents/DialChecks.txt")" = "84"
  echo "84 face / color / state encoding checks passed"
  for sample in Collection apex heritage polar dusk matrix summit; do
    cp "$container/Documents/$sample.png" "SharkOS-$sample.png"
  done
  for sample in Sports Waiting Navigation; do
    cp "$container/Documents/$sample.png" "SharkOS-$sample.png"
    bytes="$(stat -f%z "$container/Documents/$sample.jpg")"
    echo "$sample JPEG size: $bytes"
    test "$bytes" -le 81920
    test "$bytes" -gt 0
  done
  sleep 35
  kill -0 "$pid"
  xcrun simctl io "$device" screenshot SharkOS-after-preview.png
  xcrun simctl terminate "$device" com.sharkos.rider.dash6
  xcrun simctl launch "$device" com.sharkos.rider.dash6 -dial-preview -AppleLanguages '(zh-Hans)'
  sleep 5
  xcrun simctl io "$device" screenshot SharkOS-Gallery.png
  xcrun simctl terminate "$device" com.sharkos.rider.dash6
  xcrun simctl launch "$device" com.sharkos.rider.dash6 -panel-preview -AppleLanguages '(zh-Hans)'
  sleep 4
  xcrun simctl io "$device" screenshot SharkOS-Panel.png
  xcrun simctl terminate "$device" com.sharkos.rider.dash6
  launch="$(xcrun simctl launch --stderr="$stage/stderr.txt" "$device" com.sharkos.rider.dash6 -receiver-preview -AppleLanguages '(zh-Hans)')"
  sleep 7
  kill -0 "$(echo "$launch" | awk '{print $NF}')"
  grep -q 'yadea.shark2-6-960x368' "$container/Library/Application Support/VehiclePresets/v1.json"
  xcrun simctl io "$device" screenshot SharkOS-CarPlay.png
  exit 0
fi
xcrun lipo "$app/SharkOS" -verify_arch arm64
ditto -c -k --keepParent "$stage/Payload" SharkOS-0.5.1-unsigned.ipa
unzip -tq SharkOS-0.5.1-unsigned.ipa
shasum -a 256 SharkOS-0.5.1-unsigned.ipa
