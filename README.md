<p align="center">
  <img src="docs/icon.png" width="128" alt="Zola Fresh">
</p>
<h1 align="center">Zola Fresh · Free Mac Cleaner & Video Compressor</h1>
<p align="center">
  Find duplicate files, review app caches and shrink 4K footage to 1080p on your Mac.<br>
  Ücretsiz Mac temizleme, kopya dosya bulma ve video sıkıştırma uygulaması.
</p>
<p align="center">
  <a href="https://github.com/galipcandmr/zola-fresh-mac-cleaner/releases/latest/download/Zola-Fresh-Apple-Silicon.zip"><strong>⬇ Download for Mac · Mac için indir</strong></a>
  &nbsp; · &nbsp; <a href="https://github.com/galipcandmr/zola-fresh-mac-cleaner/releases/latest">Release notes</a>
  &nbsp; · &nbsp; <a href="README.tr.md">Türkçe rehber</a>
</p>
<p align="center">Apple Silicon · macOS 14+ · Turkish interface · Free and open source</p>

![Zola Fresh video compression queue and hardware settings](docs/video.png)

## Where did the disk space go?

A few minutes of high-bitrate 4K footage can take up more room than weeks of browser caches. Zola Fresh lets you compare both before deciding what to keep. Everything runs locally, with no subscription, account or cloud upload.

| Task | Open in the app | What you can review |
| --- | --- | --- |
| Free up disk space | Akıllı Temizlik | Cache sizes, recent items and potential video savings |
| Compress video | Video sıkıştır | HEVC output size, queue progress, time remaining and verification |
| Find duplicates | Büyük ve kopya dosyalar | Large files and matching content across folders |
| Clean editing drives | Kurgu Diskleri | Render previews and media caches on external storage |
| Review AI app caches | Yapay Zekâ Araçları | Recognized Claude, Antigravity and Codex caches and old logs |
| Remove an app | Uygulama Kaldırıcı | App bundles and related files before removal |

![Smart Cleanup with age protection and a video folder option](docs/cleanup.png)

## Install

1. [Download the Apple Silicon ZIP](https://github.com/galipcandmr/zola-fresh-mac-cleaner/releases/latest/download/Zola-Fresh-Apple-Silicon.zip), extract it and drag **Zola Fresh.app** to Applications. FFmpeg and FFprobe are included.
2. The public build is ad-hoc signed and has not been notarized by Apple. macOS may block it. Check the SHA-256 digest in the [release](https://github.com/galipcandmr/zola-fresh-mac-cleaner/releases/latest) or build from source below.
3. Choose **Akıllı Temizlik → Mac’i tara** for a scan. Review the selection before confirming. Some protected folders may be unavailable without Full Disk Access.

## Before you clean

- Removal defaults to Trash. Disk space is reclaimed when Trash is emptied. Use **Ayarlar → Koruma** to exclude important folders.
- The dedicated AI review starts with nothing selected. It skips running apps during cleanup and always uses Trash. Its age filter applies to logs only.
- Video compression is lossy. Inspect the output, keep backups and check editing project links before moving originals. Zola Fresh never relinks projects. A JSON export includes local file paths.
- Standard 8-bit and 10-bit SDR 4:2:0 footage is supported. The queue skips HDR, alpha, ProRes 4:2:2, embedded subtitles and multiple video streams. Audio must be compatible with MOV stream copying. Custom camera metadata may be lost.
- The interface is currently in Turkish. [Read the full Turkish guide](README.tr.md).

## Build from source

Use an Apple Silicon Mac with Xcode 26 or later. The first build downloads the pinned FFmpeg source archive, checks its SHA-256 and compiles local-only tools.

~~~sh
git clone https://github.com/galipcandmr/zola-fresh-mac-cleaner.git
cd zola-fresh-mac-cleaner
./build.sh
open "Zola Fresh.app"
~~~

Run ./Tests/smoke.sh after building. The tests use a separate FFmpeg with lavfi and libx264 on PATH to create synthetic videos. Set FIXTURE_FFMPEG to its absolute path if necessary. Tests cover portrait rotation, 10-bit conversion, filename collisions, queue processing, age filters and AI cache exclusions.

## Contribute

If Zola Fresh helped you reclaim space, **star this repository** so others can find it. [Report a bug or suggest an improvement](https://github.com/galipcandmr/zola-fresh-mac-cleaner/issues). Include your macOS version and chip. Remove personal paths, project names and logs before posting.

## License

The Swift app builds on KurguTemiz under the [MIT license](LICENSE). The release includes separate FFmpeg and FFprobe executables under [LGPL 2.1 or later](Resources/COPYING.LGPLv2.1). See the [build script](scripts/build-ffmpeg.sh), [source archive](https://github.com/galipcandmr/zola-fresh-mac-cleaner/releases/download/v1.1.0/ffmpeg-8.1.4.tar.xz) and [notices](Resources/ThirdParty.txt).
