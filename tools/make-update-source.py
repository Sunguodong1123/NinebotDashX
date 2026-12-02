"""Create the release asset consumed by both update buttons and by SideStore."""
import argparse
from datetime import datetime, timezone
import json
from pathlib import Path, PurePosixPath
import plistlib
import re
import subprocess
from zipfile import ZipFile

parser = argparse.ArgumentParser()
parser.add_argument("ipa", type=Path)
parser.add_argument("apk", type=Path)
parser.add_argument("--aapt", default="aapt")
parser.add_argument("--output", type=Path, required=True)
args = parser.parse_args()

for package in (args.ipa, args.apk):
    with ZipFile(package) as archive:
        blocked = {"carplayidentity", "bundledidentity", "identityimport"}
        for name in archive.namelist():
            path = PurePosixPath(name.lower())
            if blocked.intersection(path.parts) or path.suffix in {".p7b", ".cer", ".x963", ".p12"}:
                parser.error(f"Public package contains an identity resource: {package.name}")

with ZipFile(args.ipa) as archive:
    info = plistlib.loads(archive.read("Payload/NinebotDashX.app/Info.plist"))
version = info["CFBundleShortVersionString"]
build = int(info["CFBundleVersion"])
tag = f"v{version}-build{build}"
repo = "https://github.com/huajiaoshu520/NinebotDashX"
base = f"{repo}/releases/download/{tag}"
feed = f"{repo}/releases/latest/download/NinebotDashX-source.json"
icon = f"https://raw.githubusercontent.com/huajiaoshu520/NinebotDashX/{tag}/ios/NinebotDashX/Assets.xcassets/AppIcon.appiconset/icon1024.png"
package = subprocess.check_output([args.aapt, "dump", "badging", args.apk], text=True).splitlines()[0]
android = dict(re.findall(r"(\w+)='([^']+)'", package))
android_version = android["versionName"]
if (info["CFBundleIdentifier"] != "com.huajiaoshu520.ninebotdashx" or android["name"] != "app.ninebot.dash"
        or args.ipa.name != f"NinebotDashX-{version}-build{build}-unsigned.ipa"
        or args.apk.name != f"NinebotDashX-android-{android_version}.apk"):
    parser.error("Package identifiers or filenames do not match the release")
date = datetime.now(timezone.utc).isoformat(timespec="seconds").replace("+00:00", "Z")
entry = dict(version=version, buildVersion=str(build), date=date, downloadURL=f"{base}/{args.ipa.name}",
             size=args.ipa.stat().st_size, minOSVersion=info["MinimumOSVersion"])
app = dict(name="NinebotDashX", bundleIdentifier=info["CFBundleIdentifier"], developerName="huajiaoshu520",
           localizedDescription="九号五寸仪表投屏，支持内置表盘、主题商店、高德与百度骑行导航、蓝牙与 GPS 混合测速。", iconURL=icon,
           versions=[entry], appPermissions=dict(entitlements=[], privacy={
               k: v for k, v in info.items() if k.endswith("UsageDescription")}))
source = dict(name="NinebotDashX", identifier="com.huajiaoshu520.ninebotdashx.source", sourceURL=feed,
              website=repo, iconURL=icon, apps=[app], news=[],
              dashRelease=dict(tag=tag, iosVersion=version, iosBuild=build,
                               androidVersion=android_version, androidCode=int(android["versionCode"])))
args.output.write_text(json.dumps(source, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
