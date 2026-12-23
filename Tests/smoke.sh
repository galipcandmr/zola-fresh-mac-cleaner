#!/bin/bash
set -eu
# The fixture generator needs lavfi and libx264. The application uses the bundled binaries.
cd "$(dirname "$0")/.."
if [[ -z "${FIXTURE_FFMPEG:-}" ]]; then
  FIXTURE_FFMPEG=$(command -v ffmpeg) || { echo "Install ffmpeg with libx264 or set FIXTURE_FFMPEG to an absolute path."; exit 1; }
fi
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
for tool in ffmpeg ffprobe; do
  src="$PWD/Resources/$tool"
  if [[ ! -x "$src" ]]; then src=$(command -v "$tool"); fi
  ln -s "$src" "$tmp/$tool"
done
swiftc Sources/zola_fresh/{Video,Core/FileUtils,Core/Models}.swift Tests/main.swift -o "$tmp/test"
swiftc -parse-as-library Sources/zola_fresh/{Queue,Video,Core/*,Cleaners/*}.swift Tests/Integration.swift -o "$tmp/integration"
cd "$tmp"
"${FIXTURE_FFMPEG:-./ffmpeg}" -v error -f lavfi -i testsrc2=size=3840x2160:rate=30 -f lavfi -i sine -t 1 -c:v libx264 -preset ultrafast -crf 10 -c:a aac a.mp4
"${FIXTURE_FFMPEG:-./ffmpeg}" -v error -display_rotation:v:0 90 -i a.mp4 -c copy b.mp4
"${FIXTURE_FFMPEG:-./ffmpeg}" -v error -f lavfi -i testsrc2=size=2160x3840:rate=60 -t 1 -pix_fmt yuv420p10le -c:v libx264 -preset ultrafast -crf 10 -colorspace bt709 -color_trc bt709 -color_primaries bt709 c.mov
./test
./integration
