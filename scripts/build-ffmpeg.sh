#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
project="$PWD"
mkdir -p .build/ffmpeg
cd .build/ffmpeg
version=8.1.4
archive="ffmpeg-$version.tar.xz"
if [[ ! -f "$archive" ]]; then
  curl -fL --retry 3 "https://ffmpeg.org/releases/$archive" -o "$archive"
fi
echo "8155bdaf6640bfcec206d543a152832d1737a225eb64edf7d9e4f912f0f04bac  $archive" | shasum -a 256 -c -
tar xf "$archive"
cd "ffmpeg-$version"
export MACOSX_DEPLOYMENT_TARGET=14.0
./configure --disable-doc --disable-debug --disable-network --disable-ffplay \
  --disable-autodetect --enable-videotoolbox --enable-audiotoolbox --enable-zlib \
  --disable-avdevice --disable-encoders --enable-encoder=hevc_videotoolbox,wrapped_avframe,pcm_s16le,aac,h264_videotoolbox \
  --disable-muxers --enable-muxer=mov,mp4,null --disable-filters \
  --enable-filter=scale,format,setsar,transpose,hflip,vflip,rotate,trim,atrim,aresample,aformat,anull,null,testsrc2,sine \
  --disable-protocols --enable-protocol=file,pipe --disable-indevs --disable-outdevs
make -j"$(sysctl -n hw.activecpu)" ffmpeg ffprobe
cp ffmpeg ffprobe "$project/Resources/"
for tool in ffmpeg ffprobe; do
  codesign --force --sign - "$project/Resources/$tool"
done
