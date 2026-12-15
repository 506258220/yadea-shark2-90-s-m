# SPDX-License-Identifier: GPL-3.0-or-later
"""Generate an isolated iPhone target using the repository's native receiver."""
import json
import pathlib
import plistlib
import shutil
import subprocess
import sys

root = pathlib.Path(__file__).resolve().parents[1]
stage = pathlib.Path(sys.argv[1]).resolve()
src = stage / "project"
src.mkdir()
app = src / "App"
shutil.copytree(root / "App", app, ignore=shutil.ignore_patterns(
    "AppDelegate.swift", "BundledIdentity", "AppIcon.appiconset", "*.p7b", "*.x963", "*.cer"))
for folder in ("Sources", "Vendor", "LICENSES"):
    shutil.copytree(root / folder, src / folder)
(src / "Tools").mkdir()
shutil.copy(root / "Tools/generate_project.py", src / "Tools")
for path in (root / "SharkOS/iOS").glob("*.swift"):
    if (app / path.name).exists():
        raise ValueError(f"Source collision: {path.name}")
    shutil.copy(path, app)

info = plistlib.loads((app / "Info.plist").read_bytes())
keys = ("NSBonjourServices", "NSCameraUsageDescription", "NSMicrophoneUsageDescription",
        "NSAppTransportSecurity", "NSPhotoLibraryAddUsageDescription", "UTExportedTypeDeclarations")
info = {k: info[k] for k in keys}
info.update(CFBundleIdentifier="$(PRODUCT_BUNDLE_IDENTIFIER)", CFBundleDisplayName="SharkOS",
            CFBundleExecutable="$(EXECUTABLE_NAME)", CFBundleName="SharkOS", CFBundleVersion="9",
            UIBackgroundModes=["location", "bluetooth-central", "audio"],
            UIApplicationSceneManifest=dict(UIApplicationSupportsMultipleScenes=False),
            CFBundleShortVersionString="1.0.0", CFBundlePackageType="APPL",
            CFBundleInfoDictionaryVersion="6.0", CFBundleDevelopmentRegion="zh-Hans",
            SharkEmbeddedReceiver=True, UILaunchScreen={}, LSApplicationQueriesSchemes=["carwithin"],
            UISupportedInterfaceOrientations=["UIInterfaceOrientationPortrait",
                "UIInterfaceOrientationLandscapeLeft", "UIInterfaceOrientationLandscapeRight"],
            NSAppleMusicUsageDescription="显示系统音乐 App 正在播放的歌曲，并控制播放和切歌。",
            NSLocalNetworkUsageDescription="连接雅迪仪表、发送表盘或 CarPlay 画面，按需提供局域网预览。",
            NSLocationWhenInUseUsageDescription="记录轨迹、显示车速和路线或识别当前 Wi-Fi。开启锁屏骑行时会在后台继续定位。",
            NSBluetoothAlwaysUsageDescription="读取所选设备电量、订阅雅迪状态或连接投屏配件。")
(app / "Info.plist").write_bytes(plistlib.dumps(info))
for strings in app.glob("Localization/*.lproj/InfoPlist.strings"):
    strings.write_text('"CFBundleDisplayName" = "SharkOS";\n', encoding="utf-8")

icons = app / "Assets.xcassets/AppIcon.appiconset"
icons.mkdir()
shutil.copy(stage / "AppIcon.png", icons)
(icons / "Contents.json").write_text(json.dumps({
    "images": [dict(filename="AppIcon.png", idiom="universal", platform="ios", size="1024x1024")],
    "info": dict(author="xcode", version=1)
}))
subprocess.run([sys.executable, src / "Tools/generate_project.py"], check=True)
project = src / "TDSCarKit.xcodeproj/project.pbxproj"
pbx = plistlib.loads(subprocess.check_output(["plutil", "-convert", "xml1", "-o", "-", project]))
objects = pbx["objects"]
main = next(k for k, obj in objects.items() if obj.get("isa") == "PBXNativeTarget"
            and obj["name"] == "TDSCarKit")
target = objects[main]
objects[pbx["rootObject"]]["targets"] = [main]
target["dependencies"] = []
target["buildPhases"] = [k for k in target["buildPhases"]
                         if objects[k]["isa"] != "PBXCopyFilesBuildPhase"]
for key in objects[target["buildConfigurationList"]]["buildConfigurations"]:
    objects[key]["buildSettings"].update(PRODUCT_BUNDLE_IDENTIFIER="com.sharkos.rider.dash6",
        TARGETED_DEVICE_FAMILY="1", PRODUCT_NAME="SharkOS", SUPPORTS_MACCATALYST="NO")
objects[target["productReference"]]["path"] = "SharkOS.app"
project.write_bytes(plistlib.dumps(pbx))
scheme = project.parent / "xcshareddata/xcschemes/TDSCarKit.xcscheme"
scheme.write_text(scheme.read_text().replace("TDSCarKit.app", "SharkOS.app"))
