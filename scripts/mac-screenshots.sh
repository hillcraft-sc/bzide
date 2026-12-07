#!/bin/zsh
# Takes the Mac App Store screenshots of Bzide for the Mac, using the debug-only
# launch arguments in Shared/ScreenshotScript.swift (the iPhone set's, see
# scripts/screenshots.sh).
#
#   SCREENSHOT_SERVER=https://demo.navidrome.org SCREENSHOT_USER=demo SCREENSHOT_PASSWORD=demo \
#     scripts/mac-screenshots.sh <output folder>
#
# It builds a separate copy of the app (its own bundle ID, ad hoc signed, no
# WeatherKit), so its sign-in, settings and Keychain are its own and the Bzide you
# use every day is neither signed out nor touched. The album ids are from
# Navidrome's demo server (Creative Commons music), so the screenshots show no
# commercial artwork. The music plays out loud.
#
# The window is set to 1440 x 900 points (by the app itself, see
# BzideMac/MacScreenshotWindow.swift) and captured on its own, which is
# 2880 x 1800 pixels on a Retina display, one of the sizes the Mac App Store
# takes (2880 x 1800, 2560 x 1600, 1440 x 900, 1280 x 800). The PNGs go in
# <output folder>; scripts/compose-mac-screenshots.swift makes the App Store
# images from them in <output folder>/upload.
#
# To retake one shot: SCREENSHOT_ONLY=<its name>, e.g. 02-home.
set -euo pipefail

out=$1
cd "$(dirname "$0")/.."
mkdir -p "$out"
work=$(mktemp -d)
bundle=com.erichebert.musicapp.mac.screenshots

cat > "$work/screenshots.entitlements" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>com.apple.security.app-sandbox</key><true/>
<key>com.apple.security.network.client</key><true/>
</dict></plist>
PLIST

xcodebuild -project MusicApp.xcodeproj -scheme BzideMac -configuration Debug -destination 'platform=macOS' \
  -derivedDataPath "$work/derived" -quiet build \
  PRODUCT_BUNDLE_IDENTIFIER=$bundle CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= \
  CODE_SIGN_ENTITLEMENTS="$work/screenshots.entitlements" PROVISIONING_PROFILE_SPECIFIER=
app="$work/derived/Build/Products/Debug/Bzide.app"
binary="$app/Contents/MacOS/Bzide"

# Start from nothing: the copy's own sandbox container (never the real app's) and
# its Keychain items, so an earlier run can't make the demo sign-in ask to switch accounts.
rm -rf "$HOME/Library/Containers/$bundle"
security delete-generic-password -s MusicApp.server.screenshots >/dev/null 2>&1 || true
security delete-generic-password -s MusicApp.audiobookshelf.screenshots >/dev/null 2>&1 || true

pid=""
stop() { [[ -n $pid ]] && kill "$pid" 2>/dev/null || true; pid=""; }
trap 'stop; rm -rf "$work"' EXIT

# name, seconds to wait, then the launch arguments.
shot() {
  local name=$1 wait=$2
  shift 2
  if [[ -n ${SCREENSHOT_ONLY:-} && $name != "$SCREENSHOT_ONLY" ]]; then return 0; fi
  stop
  SCREENSHOT_SERVER=${SCREENSHOT_SERVER:-} SCREENSHOT_USER=${SCREENSHOT_USER:-} SCREENSHOT_PASSWORD=${SCREENSHOT_PASSWORD:-} \
    "$binary" "$@" >/dev/null 2>&1 &
  pid=$!
  sleep 6
  sleep "$wait"
  local id
  id=$(swift scripts/window-id.swift "$pid")
  screencapture -x -o -l "$id" "$out/$name.png"
  echo "$out/$name.png ($(sips -g pixelWidth -g pixelHeight "$out/$name.png" | awk '/pixel/{printf "%s ", $2}'))"
}

fairytale=4ArIoYRbh0CaV7mFckEkXe   # Natasha Beller, Fairytale
chillhop=1PzQ7ahygHNPRAOSa8la67    # Chillhop Essentials - Fall 2016
slip=2ilrD9t8Kda9ozUDLBqBE1        # Nine Inch Nails, The Slip (has lyrics)

light=(-screenshotTheme light)
home=(-screenshot library -screenshotShowAll YES -recentlyAddedCollapsed NO -recentlyPlayedCollapsed NO
  -spinItBackCollapsed NO -screenshotAlbum $chillhop -screenshotSeek 40)

shot 01-player 12 -screenshot nowPlaying -screenshotAlbum $fairytale -screenshotSeek 79 $light
shot 02-home 15 "${home[@]}" $light
shot 03-album 15 -screenshot album -screenshotAlbum $fairytale -screenshotSeek 79 $light
shot 04-visualizer 15 -screenshot visualizer -screenshotAlbum $chillhop -screenshotSeek 90 \
  -visualizerStyle spectrum -visualizerColors multicolor $light
shot 05-radio 15 -screenshot findStations -screenshotStationGenre jazz -screenshotAlbum $chillhop -screenshotSeek 40 $light
shot 06-lyrics 12 -screenshot lyrics -screenshotAlbum $slip -screenshotTrack 2 -screenshotSeek 60 $light
shot 07-themes 15 "${home[@]}" -screenshotTheme tokyoNight

stop
[[ -n ${SCREENSHOT_ONLY:-} ]] || swift scripts/compose-mac-screenshots.swift "$out"
