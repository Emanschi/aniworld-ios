#!/bin/bash
# Compiles the app under Linux with Apples SDK (xtool), without a Mac: finds compile errors before the release
# build and creates an unsigned test IPA. The release itself is still built on GitHub.
#   xtool.sh setup <Xcode_27.x.xip>     once; the user downloads the .xip and accepts Apple's licence
#   xtool.sh build [release|debug]      builds the working tree, the IPA ends up in $WORK/xtool/out
# See CONTRIBUTING-AGENTS.md.
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
V=2.0.0-beta.5
SHA=40f3e09574912254486c3f27456618409e7cb305b1997e59ddbe09b4f42f14b9
X=$WORK/xtool
mkdir -p "$X/home" "$X/out"

# xtool looks for its data in the home folder of the container user, so that one is mounted.
xtool() {
  docker run --rm --user "$(id -u):$(id -g)" -e HOME=/home/ubuntu -e USER=builder -e LOGNAME=builder \
    -v "$X/home:/home/ubuntu" -v "$X:/w" "${EXTRA[@]}" -w /w/proj "$SWIFT_IMAGE" /w/squashfs-root/AppRun "$@"
}
EXTRA=()

case "${1:-}" in
  setup)
    xip=$(realpath "${2:?path to the Xcode .xip missing}")
    setup_xcodegen
    fetch "https://github.com/xtool-org/xtool/releases/download/$V/xtool-x86_64.AppImage" $SHA "$X/xtool.AppImage"
    mkdir -p "$X/proj"
    if [ ! -d "$X/squashfs-root" ]; then
      chmod +x "$X/xtool.AppImage"
      in_swift 'cd xtool && ./xtool.AppImage --appimage-extract > /dev/null'
    fi
    EXTRA=(-v "$xip:/xcode.xip:ro")
    xtool xcode install --slim /xcode.xip | tr '\r' '\n' | tail -2
    ;;
  build)
    conf=${2:-release}
    sync_project xtool/proj
    printf 'version: 1\nproject: AniworldIOS.xcodeproj\nscheme: AniworldIOS\n' > "$X/proj/xtool.yml"
    generate_project xtool/proj
    # Always from scratch: takes about 3 minutes, but xtool's incremental builds are not reliable yet.
    rm -rf "$X/proj/xtool"
    bin=$X/home/.config/xtool/components/darwin-toolchain/bin
    # xtool only unpacks its tools during the first build (which then fails for the reason below).
    [ -d "$bin" ] || { echo "First run: unpacking tools"; xtool dev build -c "$conf" > /dev/null 2>&1 || true; rm -rf "$X/proj/xtool"; }
    # Two gaps of the beta, see the comments in the wrappers.
    rm -f "$bin/llvm-lib" "$bin/strip"
    install -m 755 "$HERE/libtool-wrapper.sh" "$bin/llvm-lib"
    install -m 755 "$HERE/strip-wrapper.sh" "$bin/strip"
    xtool dev build -c "$conf" > "$X/out/build.log" 2>&1 && ok=1 || ok=0
    tr '\r' '\n' < "$X/out/build.log" | grep -E '^error:' | sort -u | cut -c1-300 || true
    [ $ok = 1 ] || { echo "Build failed, log: $X/out/build.log"; exit 1; }
    app=$(find "$X/proj/xtool" -name AniWorld.app -type d | head -1)
    rm -rf "$X/out/ipa"; mkdir -p "$X/out/ipa/Payload"
    cp -R "$app" "$X/out/ipa/Payload/"
    (cd "$X/out/ipa" && python3 -c 'import shutil; shutil.make_archive("../AniWorld-'"$conf"'", "zip", ".", "Payload")')
    mv "$X/out/AniWorld-$conf.zip" "$X/out/AniWorld-$conf.ipa"
    rm -rf "$X/out/ipa"
    ls -la "$X/out/AniWorld-$conf.ipa"
    echo "Test build only: the App Group is not in the signature, so the widgets may stay empty."
    ;;
  *) sed -n 2,7p "$0"; exit 1 ;;
esac
