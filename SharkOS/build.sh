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
            CFBundleExecutable="SharkOS", CFBundleName="SharkOS", CFBundleVersion="1",
            CFBundleShortVersionString="0.1.0", CFBundlePackageType="APPL",
            CFBundleInfoDictionaryVersion="6.0", CFBundleDevelopmentRegion="zh-Hans",
            CFBundleSupportedPlatforms=["iPhoneOS"], MinimumOSVersion="16.0",
            UIDeviceFamily=[1], LSRequiresIPhoneOS=True, UILaunchScreen={},
            UISupportedInterfaceOrientations=["UIInterfaceOrientationPortrait",
                "UIInterfaceOrientationLandscapeLeft","UIInterfaceOrientationLandscapeRight"],
            NSLocalNetworkUsageDescription="连接已加入的雅迪仪表热点并发送自定义表盘。",
            NSLocationWhenInUseUsageDescription="记录骑行轨迹并显示 GPS 车速和里程。",
            NSBluetoothAlwaysUsageDescription="扫描并读取你选择的蓝牙设备的标准电量服务。")
(app / "Info.plist").write_bytes(plistlib.dumps(info))
PY
xcrun --sdk iphoneos swiftc -swift-version 5 -parse-as-library -O \
  -target arm64-apple-ios16.0 -sdk "$(xcrun --sdk iphoneos --show-sdk-path)" \
  -module-name SharkOS -Xlinker -rpath -Xlinker @executable_path/Frameworks \
  Sources/TDSCarKitCore/{Binary,Localization}.swift \
  App/{TailingSocket,TailingProtocol,TailingDisplayProfile,Zeeho62MediaSize,NinebotUDPSocket,YadeaProtocol,YadeaConnection}.swift \
  SharkOS/iOS/*.swift -o "$app/SharkOS"
plutil -lint "$app/Info.plist"
xcrun lipo "$app/SharkOS" -verify_arch arm64
ditto -c -k --keepParent "$stage/Payload" SharkOS-0.1.0-unsigned.ipa
unzip -t SharkOS-0.1.0-unsigned.ipa
shasum -a 256 SharkOS-0.1.0-unsigned.ipa
