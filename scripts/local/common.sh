# Shared by isim.sh and xtool.sh. Everything runs in containers; downloads and builds stay outside the repo.
set -euo pipefail
REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
HERE=$REPO/scripts/local
WORK=${ANIWORLD_LOCAL:-$HOME/.cache/aniworld-local}
# For our tools (XcodeGen); the app itself is compiled with the version in xtool.sh.
SWIFT_IMAGE=swift:6.4
XCODEGEN_VERSION=2.49.1
mkdir -p "$WORK"

# fetch <url> <sha256> <file>
fetch() {
  [ -f "$3" ] || curl -fsSL --retry 3 -o "$3.part" "$1"
  [ -f "$3" ] || { echo "$2  $3.part" | sha256sum -c - && mv "$3.part" "$3"; }
}

# in_swift <command>: runs in the Swift container, $WORK is /w
in_swift() {
  docker run --rm --user "$(id -u):$(id -g)" -e HOME=/w/home -e USER=builder -e LOGNAME=builder \
    -v "$WORK:/w" -w /w "$SWIFT_IMAGE" bash -c "$1"
}

setup_xcodegen() {
  mkdir -p "$WORK/home"
  [ -x "$WORK/XcodeGen/.build/release/xcodegen" ] && return
  [ -d "$WORK/XcodeGen" ] || git clone -q --depth 1 -b "$XCODEGEN_VERSION" https://github.com/yonaskolb/XcodeGen.git "$WORK/XcodeGen"
  in_swift 'cd XcodeGen && swift build -c release --product xcodegen'
}

# sync_project <dir>: copies the working tree (tracked and new files) to $WORK/<dir>
sync_project() {
  local dest=$WORK/$1
  mkdir -p "$dest"
  rm -rf "$dest/App" "$dest/Widgets" "$dest/Shared" "$dest/Sources" "$dest/AniworldIOS.xcodeproj"
  (cd "$REPO" && git ls-files -co --exclude-standard | while read -r f; do [ -e "$f" ] && echo "$f"; done | tar -cf - -T -) \
    | tar -xf - -C "$dest"
}

generate_project() {
  in_swift "cd $1 && /w/XcodeGen/.build/release/xcodegen generate" > "$WORK/xcodegen.log" 2>&1 || { cat "$WORK/xcodegen.log"; exit 1; }
}
