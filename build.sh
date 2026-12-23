#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ ! -x Resources/ffmpeg || ! -x Resources/ffprobe ]]; then
  ./scripts/build-ffmpeg.sh
fi
swift build -c release
bundle="Zola Fresh.app"
app="$bundle/Contents"
mkdir -p "$app"/{MacOS,Resources}
cp .build/release/zola_fresh "$app/MacOS/"
cp Resources/Info.plist "$app/"
cp LICENSE Resources/{AppIcon.icns,COPYING.LGPLv2.1,ThirdParty.txt,ffmpeg,ffprobe} "$app/Resources/"
codesign --force --deep --sign - "$bundle"
codesign --verify --deep --strict "$bundle"
