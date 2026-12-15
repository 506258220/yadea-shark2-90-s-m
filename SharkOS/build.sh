#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
app="$stage/Payload/SharkOS.app"
mkdir -p "$app"
python3 - "$app" <<'PY'
import pathlib, plistlib, sys
app = pathlib.Path(sys.argv[1])
info = dict(CFBundleIdentifier="com.sharkos.rider.dash6", CFBundleDisplayName="SharkOS",
            CFBundleExecutable="SharkOS", CFBundleName="SharkOS", CFBundleVersion="7",
            UIBackgroundModes=["location","bluetooth-central","audio"],
            UIApplicationSceneManifest=dict(UIApplicationSupportsMultipleScenes=False),
            CFBundleIcons=dict(CFBundlePrimaryIcon=dict(CFBundleIconFiles=["Shark60"])),
            CFBundleShortVersionString="0.4.0", CFBundlePackageType="APPL",
            CFBundleInfoDictionaryVersion="6.0", CFBundleDevelopmentRegion="zh-Hans",
            CFBundleSupportedPlatforms=["iPhoneOS"], MinimumOSVersion="16.0",
            UIDeviceFamily=[1], LSRequiresIPhoneOS=True, UILaunchScreen={},
            UISupportedInterfaceOrientations=["UIInterfaceOrientationPortrait",
                "UIInterfaceOrientationLandscapeLeft","UIInterfaceOrientationLandscapeRight"],
            NSLocalNetworkUsageDescription="连接已加入的雅迪仪表热点并发送自定义表盘。",
            NSLocationWhenInUseUsageDescription="记录骑行轨迹、显示车速和路线。开启锁屏骑行时会在后台继续定位。",
            NSBluetoothAlwaysUsageDescription="读取所选设备的标准电量或订阅雅迪状态通知。")
(app / "Info.plist").write_bytes(plistlib.dumps(info))
PY
swift SharkOS/Icon.swift "$app"
sdk=iphoneos
target=arm64-apple-ios16.0
if [[ "${1:-}" == simulator ]]; then
  sdk=iphonesimulator
  target="$(uname -m)-apple-ios16.0-simulator"
  plutil -replace CFBundleSupportedPlatforms.0 -string iPhoneSimulator "$app/Info.plist"
  plutil -remove LSRequiresIPhoneOS "$app/Info.plist"
fi
xcrun --sdk "$sdk" swiftc -swift-version 5 -parse-as-library -O \
  -target "$target" -sdk "$(xcrun --sdk "$sdk" --show-sdk-path)" \
  -module-name SharkOS -Xlinker -rpath -Xlinker @executable_path/Frameworks \
  Sources/TDSCarKitCore/{Binary,Localization}.swift \
  App/{TailingSocket,TailingProtocol,TailingDisplayProfile,Zeeho62MediaSize,NinebotUDPSocket,YadeaProtocol,YadeaConnection,YadeaVehicleBLEProtocol}.swift \
  SharkOS/iOS/*.swift -o "$app/SharkOS"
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
  for n in {1..40}; do
    sleep 1
    kill -0 "$pid"
    if [[ -s "$container/Documents/Navigation.png" ]]; then break; fi
  done
  xcrun simctl io "$device" screenshot SharkOS-simulator.png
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
  exit 0
fi
xcrun lipo "$app/SharkOS" -verify_arch arm64
ditto -c -k --keepParent "$stage/Payload" SharkOS-0.4.0-unsigned.ipa
unzip -t SharkOS-0.4.0-unsigned.ipa
shasum -a 256 SharkOS-0.4.0-unsigned.ipa
