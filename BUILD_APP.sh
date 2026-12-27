#!/usr/bin/env bash
#
# BUILD_APP.sh — build "My Business Manager.app" from the Swift code in this folder.
#
# ────────────────────────────────────────────────────────────────────────────────────────────────────
# READ THIS -> Run ./INSTALL_APP.sh, not this script. Don't run BUILD_APP.sh directly.
# INSTALL_APP.sh checks the tools, runs the tests, calls this script and installs the app.
# (BUILD_APP.sh on its own is for development: quick builds while the code is being changed.)
# ────────────────────────────────────────────────────────────────────────────────────────────────────
#
# What it does: compiles the app with SwiftPM (release), then puts the program, its icon, its picture for behind the
# window (Resources/) and its Info.plist together as build/My Business Manager.app and signs it so it opens on this Mac.
#
# Usage:  ./BUILD_APP.sh [options…]
#
#   (no options)   Release build for this Mac → build/My Business Manager.app
#   -d, --debug    Debug build (faster to compile)
#   -t, --test     Run the tests first; stop if one fails
#   -h, --help     This help.
#
# Needs: Xcode or the Xcode command-line tools (Swift 5.10 or newer). The compiler's output goes to build/build.log.
#
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"; cd "$HERE"
info() { echo "==> $*"; }; ok() { echo "OK  $*"; }; err() { echo "ERROR $*" >&2; }
if [[ -t 1 ]]; then C_RESET=$'\033[0m'; C_HI=$'\033[1;33m'; else C_RESET=''; C_HI=''; fi
# Prints the comment block above; the part between the two rules is shown bold and yellow on a terminal.
usage() { awk -v HI="$C_HI" -v R="$C_RESET" 'NR>=3 { if (/^#/) { sub(/^# ?/, ""); if (/^─/) { if (hi) { print HI $0 R; hi=0; next } hi=1 }; print (hi ? HI $0 R : $0) } else { exit } }' "${BASH_SOURCE[0]}"; }
CONFIG=release; TEST=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    -d|--debug) CONFIG=debug ;;
    -t|--test) TEST=1 ;;
    -h|--help) usage; exit 0 ;;
    *) err "Unknown option: $1"; echo; usage; exit 2 ;;
  esac; shift
done
command -v swift >/dev/null 2>&1 || { err "Swift is not installed (install Xcode, or run: xcode-select --install)."; exit 1; }
APP_NAME="My Business Manager"; BUNDLE_ID="com.mattwalker.mybusinessmanager"; PRODUCT="MyBusinessManager"
VERSION="$(sed -n 's/.*version = "\([^"]*\)".*/\1/p' Sources/MyBusinessManagerCore/Version.swift)"; [[ -n "$VERSION" ]] || VERSION="0.0.0"
[[ -f Resources/Wallpaper/app-Business_Management.png ]] || { err "The picture for behind the window is missing (Resources/Wallpaper/app-Business_Management.png)."; exit 1; }
[[ -d Help/pictures ]] || { err "The pictures of the pages' help are missing (Help/pictures; make them with tools/help_pictures/make.sh)."; exit 1; }
mkdir -p build
# the app is assembled in a fresh folder and swapped in at the end: a failed compile never leaves an older
# app looking like a new one, and nothing outside build/ is ever removed
STAGE_NAME="stage.$$"
STAGE="$HERE/build/$STAGE_NAME"
APP="$STAGE/$APP_NAME.app"
FINAL="$HERE/build/$APP_NAME.app"
mkdir -p "$STAGE"
# however the script ends, only THIS run's own stage folder goes: it is removed by its own name from inside build/,
# and only when that name is exactly stage.<this run's number>
trap 'rc=$?; ( cd "$HERE/build" 2>/dev/null && [[ "$STAGE_NAME" =~ ^stage\.[0-9]+$ && -d "$STAGE_NAME" ]] && rm -r -- "./$STAGE_NAME" ) || true; exit $rc' EXIT

if [[ $TEST -eq 1 ]]; then
  info "Running the tests…"
  if ! swift test > build/test.log 2>&1; then
    grep -E "error:|failed" build/test.log | head -n 30 >&2; err "A test failed (the full output is in build/test.log)."; exit 1
  fi
  ok "$(grep -c "' passed (" build/test.log) tests passed"
fi

info "Compiling ($CONFIG)…"
if ! swift build -c "$CONFIG" --product "$PRODUCT" > build/build.log 2>&1; then
  grep -E "error:" build/build.log | head -n 30 >&2
  err "The build failed (the full output is in build/build.log)."; exit 1
fi
BIN="$(swift build -c "$CONFIG" --show-bin-path)/$PRODUCT"
[[ -x "$BIN" ]] || { err "The build did not produce the program (expected $BIN)."; exit 1; }

info "Assembling the app…"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/$APP_NAME"
# the picture behind the window travels inside the app (it is copied into a new data folder's images/)
cp -R Resources/Wallpaper "$APP/Contents/Resources/Wallpaper"
# the pictures of each page's help travel inside the app (the Help button reads them from Contents/Resources/Help)
mkdir -p "$APP/Contents/Resources/Help"
cp -R Help/pictures "$APP/Contents/Resources/Help/pictures"
if [[ -f icon/MyBusinessManager.icns ]]; then cp icon/MyBusinessManager.icns "$APP/Contents/Resources/MyBusinessManager.icns"; else err "The icon is missing (icon/MyBusinessManager.icns; make it with icon/make_icns.sh)."; exit 1; fi
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>$APP_NAME</string>
  <key>CFBundleDisplayName</key><string>$APP_NAME</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleExecutable</key><string>$APP_NAME</string>
  <key>CFBundleIconFile</key><string>MyBusinessManager</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.business</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSHumanReadableCopyright</key><string>My Business Manager — your business records as plain folders and files you can always read.</string>
  <key>NSDesktopFolderUsageDescription</key><string>My Business Manager reads and writes the data folder you chose, and files you add, when they are inside your Desktop folder.</string>
  <key>NSDocumentsFolderUsageDescription</key><string>My Business Manager reads and writes the data folder you chose, and files you add, when they are inside your Documents folder.</string>
  <key>NSDownloadsFolderUsageDescription</key><string>My Business Manager reads files you add from your Downloads folder, and saves copies there when you ask.</string>
  <key>NSRemovableVolumesUsageDescription</key><string>My Business Manager reads and writes the data folder you chose when it is on another disk.</string>
  <key>NSNetworkVolumesUsageDescription</key><string>My Business Manager reads and writes the data folder you chose when it is on a network disk.</string>
  <key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
  <key>NSSupportsAutomaticTermination</key><false/>
  <key>NSSupportsSuddenTermination</key><false/>
</dict>
</plist>
PLIST
printf 'APPL????' > "$APP/Contents/PkgInfo"
if ! codesign --force --deep --sign - "$APP" 2> build/codesign.log; then err "Could not sign the app:"; cat build/codesign.log >&2; exit 1; fi
ok "Signed (ad hoc)"
# swap it in: the previous app is moved aside into this run's stage folder, which is the only thing cleaned up (at exit)
if [[ -e "$FINAL" ]]; then mv "$FINAL" "$STAGE/previous.app"; fi
mv "$APP" "$FINAL"
ok "Built $FINAL (version $VERSION)"
