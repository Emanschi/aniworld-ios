#!/bin/bash
# Runs the app under Linux with isim (a third-party rebuild of the iOS simulator) for clicking through and
# screenshots. isim only runs in a container without access to private files.
#   isim.sh setup                          once: container, isim, XcodeGen, patched SwiftSoup
#   isim.sh build                          builds the working tree
#   isim.sh ui <device> "<script>"         e.g. ui iphonese "wait 4; taptext Suche; wait 2; shot /w/out/a.png"
#   isim.sh preview <name> <device>        one #Preview, also widgets (streakS, contM, statL …)
# Screenshots end up in $WORK/isim/out. See CONTRIBUTING-AGENTS.md.
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
V=0.36.0
SHA=d8c53a24daa9eddbad0bc8e51efe93d3854c9f2d868f3d7f452102aa34746520
APP=isim/app/isim-$V-linux-x86_64
mkdir -p "$WORK/isim/out" "$WORK/isim/data" "$WORK/isim/app" "$WORK/isim/proj"

isim() {
  timeout -k 3 "${T:-300}" docker run --rm --user "$(id -u):$(id -g)" -e HOME=/w/home -e ISIM_DATA=/w/data \
    -e ISIM_ANIMATIONS=0 -e ISIM_SKIP_LAUNCH_SCREEN=1 -v "$WORK/isim:/w" -w /w/proj aniworld-isim \
    bash -c "export PATH=/w/app/isim-$V-linux-x86_64/bin:/usr/lib/llvm-22/bin:\$PATH; $1"
}

case "${1:-}" in
  setup)
    setup_xcodegen
    docker build -q -t aniworld-isim "$HERE/isim"
    fetch "https://github.com/kolabs-dev/isim/releases/download/v$V/isim-$V-linux-x86_64.tar.gz" $SHA "$WORK/isim.tar.gz"
    [ -d "$WORK/$APP" ] || tar -xzf "$WORK/isim.tar.gz" -C "$WORK/isim/app"
    if [ ! -d "$WORK/isim/soup" ]; then
      git -c advice.detachedHead=false clone -q --depth 1 -b 2.14.3 https://github.com/scinfu/SwiftSoup.git "$WORK/isim/soup"
      patch -s -p1 -d "$WORK/isim/soup" < "$HERE/isim/swiftsoup.patch"
    fi
    mkdir -p "$WORK/isim/home"
    # Hints of the first start are marked as seen, otherwise they cover the app.
    prefs=$WORK/isim/data/Containers/com.aniworldios.app/Library/Preferences
    mkdir -p "$prefs"
    [ -f "$prefs/com.aniworldios.app.plist" ] || python3 -c 'import plistlib, sys
plistlib.dump({k: True for k in ("sync.onboardingDismissed", "downloads.folderPromptDismissed", "notice.aniworldAccount054.seen")} | {"tutorial.seenRevision": 999}, open(sys.argv[1], "wb"))' "$prefs/com.aniworldios.app.plist"
    # Test video (23 minutes), because isim can't open the hosters' HLS streams.
    [ -f "$WORK/isim/test.mp4" ] || isim 'cd /w; ffmpeg -v error -f lavfi -i testsrc=s=640x360:r=5 -f lavfi -i sine=220 -t 1400 -c:v libx264 -preset ultrafast -pix_fmt yuv420p -c:a aac -b:a 32k test.mp4'
    ;;
  build)
    sync_project isim/proj
    P=$WORK/isim/proj
    # Changes for the test copy only; the app itself is never adapted to isim.
    sed -i 's|\.package(url: "https://github.com/scinfu/SwiftSoup.git", exact: "[0-9.]*")|.package(name: "SwiftSoup", path: "../soup")|' "$P/Package.swift"
    rm -f "$P/Package.resolved"
    cp "$HERE/isim/IsimShims.swift.txt" "$P/App/Sources/IsimShims.swift"
    cp "$HERE/isim/WidgetPreviews.swift.txt" "$P/Widgets/Sources/WidgetPreviews.swift"
    sed -i 's|AVURLAsset(url: stream.url, options|AVURLAsset(url: URL(fileURLWithPath: "/w/test.mp4"), options|' "$P/App/Sources/Player/PlayerViewModel.swift"
    generate_project isim/proj
    isim 'isim build -project AniworldIOS.xcodeproj -scheme AniworldIOS' > "$WORK/isim/out/build.log" 2>&1 && ok=1 || ok=0
    grep -E '^[^ ].*error:' "$WORK/isim/out/build.log" | sort -u | cut -c1-240 || true
    [ $ok = 1 ] && echo "OK" || { tail -3 "$WORK/isim/out/build.log"; exit 1; }
    ;;
  ui)
    T=${T:-90} isim "isim run build/AniWorld.app --device $2 --headless --script \"$3; quit\"" > "$WORK/isim/out/ui.log" 2>&1 || true
    # A wrong command stops the script, so always check for errors.
    grep -iE "bad script|not found|crash|fatal|error" "$WORK/isim/out/ui.log" | grep -v "no error" | cut -c1-200 || true
    ls -t "$WORK"/isim/out/*.png 2>/dev/null | head -5
    ;;
  preview)
    T=60 isim "isim preview build/AniWorld.app '$2' --device ${3:-iphone15} --wait 1 -o '/w/out/preview-$2.png'" | tail -1
    ;;
  *) sed -n 2,9p "$0"; exit 1 ;;
esac
