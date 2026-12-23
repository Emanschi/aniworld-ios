#!/usr/bin/env python3
"""Fill altstore-source.json for a release.

Usage: update-altstore-source.py --ipa AniWorld.ipa --version 1.2.3 --repo owner/aniworld-ios \
           [--template altstore-source.json] [--out build/altstore-source.json]

Replaces GITHUB_OWNER with the repo owner, and sets version/date/size/downloadURL of the newest
version entry and its "What's New" text (highlights from App/Resources/PatchNotes.json). The result is attached to the GitHub Release as `altstore-source.json`, so the
stable source URL is
  https://github.com/<owner>/aniworld-ios/releases/latest/download/altstore-source.json
"""
import argparse, datetime, json, os, plistlib, zipfile

ap = argparse.ArgumentParser()
ap.add_argument("--ipa", required=True)
ap.add_argument("--version", required=True)
ap.add_argument("--repo", required=True, help="owner/name")
ap.add_argument("--tag", help="release tag (default: v<version>)")
ap.add_argument("--template", default=os.path.join(os.path.dirname(__file__), "..", "altstore-source.json"))
ap.add_argument("--notes", default=os.path.join(os.path.dirname(__file__), "..", "App", "Resources", "PatchNotes.json"))
ap.add_argument("--out", default="altstore-source.json")
a = ap.parse_args()

owner, name = a.repo.split("/", 1)
tag = a.tag or f"v{a.version}"
raw = open(a.template, encoding="utf-8").read().replace("GITHUB_OWNER", owner).replace("aniworld-ios", name)
data = json.loads(raw)

ipa_url = f"https://github.com/{a.repo}/releases/download/{tag}/AniWorld.ipa"
date = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%d")
size = os.path.getsize(a.ipa)


def ipa_build_version(path):
    """CFBundleVersion of the app inside the IPA (AltStore compares it with the installed build)."""
    with zipfile.ZipFile(path) as z:
        for name in z.namelist():
            parts = name.split("/")
            if len(parts) == 3 and parts[0] == "Payload" and parts[1].endswith(".app") and parts[2] == "Info.plist":
                return str(plistlib.loads(z.read(name)).get("CFBundleVersion", "1"))
    return "1"


def whats_new(path, version):
    """Plain text for AltStore/SideStore: the highlights, or all notes of a version without highlights."""
    link = f"Alle Änderungen: https://github.com/{a.repo}/releases/tag/{tag}"
    entry = next((e for e in json.load(open(path, encoding="utf-8")) if e.get("version") == version), {})
    points = entry.get("highlights") or entry.get("notes") or []
    return "\n".join([f"• {p}" for p in points] + ([""] if points else []) + [link])


build = ipa_build_version(a.ipa)
news = whats_new(a.notes, a.version)
data["sourceURL"] = f"https://github.com/{a.repo}/releases/latest/download/altstore-source.json"
for app in data["apps"]:
    v = app["versions"][0]
    v.update(version=a.version, buildVersion=build, date=date, size=size, downloadURL=ipa_url,
             localizedDescription=news)
    # legacy (AltStore < 1.5) top-level fields
    app.update(version=a.version, versionDate=date, versionDescription=news, size=size, downloadURL=ipa_url)

os.makedirs(os.path.dirname(os.path.abspath(a.out)), exist_ok=True)
with open(a.out, "w", encoding="utf-8") as f:
    json.dump(data, f, indent=2, ensure_ascii=False)
    f.write("\n")
print(f"wrote {a.out}: version {a.version} (build {build}), {size} bytes, {ipa_url}")
