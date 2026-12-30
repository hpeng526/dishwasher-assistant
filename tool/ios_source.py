"""Create an AltStore-compatible source from the built, unsigned device IPA."""
import datetime
import json
import os
from pathlib import Path
import plistlib
from zipfile import ZipFile

ipa = Path("dishwasher-unsigned.ipa")
with ZipFile(ipa) as archive:
    info = plistlib.loads(archive.read("Payload/Runner.app/Info.plist"))
    assert "Payload/Runner.app/" + info["CFBundleExecutable"] in archive.namelist()

tag = os.environ["GITHUB_REF_NAME"]
repo = os.environ["GITHUB_REPOSITORY"]
url = f"https://github.com/{repo}/releases"
identifier = info["CFBundleIdentifier"]
version = info["CFBundleShortVersionString"]
if tag.startswith("v") and tag[1:].split("-")[0] != version:
    raise ValueError("Tag and built app version do not match")
record = {
    "version": version,
    "buildVersion": str(info["CFBundleVersion"]),
    "date": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
    "localizedDescription": f"洗碗机助手 {tag} · 离线识别 NP-UW5BH6D 面板状态",
    "downloadURL": f"{url}/download/{tag}/Dishwasher-{tag}-ios-unsigned.ipa",
    "size": ipa.stat().st_size,
    "minOSVersion": info["MinimumOSVersion"],
}
source = {
    "name": "洗碗机助手",
    "identifier": identifier + ".release",
    "sourceURL": f"{url}/latest/download/apps.json",
    "apps": [{
        "name": "洗碗机助手",
        "bundleIdentifier": identifier,
        "developerName": repo.split("/")[0],
        "subtitle": "离线识别洗碗机面板状态",
        "localizedDescription": "在手机上拍摄或选择视频，核对指示灯、程序与异常提示。",
        "iconURL": f"{url}/download/{tag}/icon.png",
        "category": "utilities",
        "tintColor": "#5349DE",
        "versions": [record],
    }],
    "news": [],
}
Path("apps.json").write_text(json.dumps(source, ensure_ascii=False, indent=2), encoding="utf-8")
