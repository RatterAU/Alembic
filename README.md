<img src="docs/icon-1024.png" width="88" align="left" hspace="14" alt="">

# Alembic

yt-dlp for iPhone. Paste a link, pick a quality, keep the file.

<br clear="left">

<picture>
  <source srcset="https://github.com/RatterAU/Alembic/raw/main/docs/promo/alembic-film-2.avif" type="image/avif">
  <img src="docs/promo/alembic-film-2.jpg" width="100%" alt="A 45-second film of Alembic: one video at every quality from 144p to 4K, then pasting a link, choosing a file type and codec, saving only part of it, cutting out sponsors, running five downloads at once, watching, taking only the sound, and the library.">
</picture>

<p align="right"><sub><a href="docs/promo/alembic-film-2.mp4">Watch with sound</a></sub></p>

<p>
<img src="docs/screenshots/media-1.2.png" width="32%" alt="The film Spring looked up in Alembic. Under the thumbnail, a row of qualities with their sizes: 1080p 81.5 MB, 720p 41.7 MB, 480p 19.2 MB. A Download button at the bottom.">
<img src="docs/screenshots/downloads-1.2.png" width="32%" alt="Three films downloading at once, each with a progress bar, speed and time left. A fourth has finished.">
<img src="docs/screenshots/library-1.2.png" width="32%" alt="The library: four saved films with thumbnails, file types, lengths and sizes. One has a bar showing it is partly watched.">
</p>

Most ways of getting a video onto an iPhone involve a laptop, or a website covered in fake Download buttons. Alembic runs the real [yt-dlp](https://github.com/yt-dlp/yt-dlp) and FFmpeg on the phone instead. Files come straight from the site to you, with no server in between and nothing to sign up for.

It works with YouTube, X, Instagram, Reddit, TikTok and [everything else yt-dlp supports](https://github.com/yt-dlp/yt-dlp/blob/master/supportedsites.md), as long as the video is public.

## Install

You need iOS 26 and [LiveContainer](https://github.com/LiveContainer/LiveContainer), SideStore or AltStore. It isn't on the App Store.

Open **[ratterau.github.io/apps](https://ratterau.github.io/apps/)** on your iPhone and add the source to whichever one you use. Alembic will be listed there, and so will its updates.

To install it by hand in LiveContainer, tap **+**, then **Install from URL**, and paste:

```
https://github.com/RatterAU/Alembic/releases/latest/download/Alembic.ipa
```

If you've never sideloaded anything, [Contrail's install guide](https://github.com/RatterAU/Contrail#option-a-livecontainer--sidestore) goes through it from the start. The steps are the same.

## What you can do with it

**Choose by size.** Every quality is listed with how big the download will be. Alembic remembers your choice for the next video.

**Take only the sound**, as M4A, MP3, Opus, FLAC or WAV. If the site already has the format you want, it's saved untouched.

**Take only a part**, by time or by chapter. The rest is never downloaded.

**Cut the sponsors out** of YouTube videos, using [SponsorBlock](https://sponsor.ajay.app). Nothing is re-encoded and the sound stays in sync.

**Queue a whole playlist or channel**, tick what you want, and run up to five downloads at once. If iOS closes the app halfway, the queue is still there when you come back, and partly downloaded files carry on from where they were.

**Watch it later.** The library remembers where you stopped. You can save to Photos, share, or turn an MKV or WebM into an MP4 without losing quality. Everything is in the Files app too.

Cover art, chapters and subtitles go inside the file. If you care which codec you get, open *Codecs and streams* and pair any video stream with any audio stream, as you would with `yt-dlp -F`.

<p>
<img src="docs/screenshots/options-dark-1.2.png" width="32%" alt="The options in Dark: file type, codecs, exact streams, clip, cover art, subtitles and sponsor cutting.">
<img src="docs/screenshots/library-dark-1.2.png" width="32%" alt="The library in Dark.">
</p>

## What it can't do

- **Private, paid or age-restricted videos.** Alembic never signs in and has no access to your accounts or cookies.
- **Live streams.** Wait for the recording.
- **Long downloads in the background.** iOS suspends apps a short while after you leave them. Keep Alembic open for the big ones. If it does get suspended you'll get a notification, and you can resume.
- **Play every format itself.** Apple's player won't open MKV or WebM. Convert them, or use VLC or Infuse.

When a site stops working, it has usually changed something and yt-dlp needs an update. Alembic checks for one by itself; you can also look in Settings.

## How it works

An iPhone app can't start another program, and yt-dlp expects to start several. Most of the code here deals with that.

- **yt-dlp** is the official release, unmodified, running on CPython 3.13 ([BeeWare's build](https://github.com/beeware/Python-Apple-support)) inside the app.
- **FFmpeg** is built as a library. When yt-dlp launches `ffmpeg`, a replacement for Python's `subprocess` calls FFmpeg's `main` on a thread and connects it with real pipes. yt-dlp can't tell the difference.
- **YouTube's JavaScript challenges**, which normally need Deno or Node, run in a hidden WebKit page with no network access.
- **SponsorBlock cuts** are moved to the next keyframe, so the pieces join without re-encoding.

The app is SwiftUI in `App/`, and the Python side is in `Engine/`. [DESIGN.md](DESIGN.md) covers how it should look and why.

### Updates and trust

yt-dlp changes often, so Alembic updates it without needing a new version of the app. It only accepts a release signed with yt-dlp's own key (`AC0CBBE6848D6A873464AF4E57CF65933B5A7581`), refuses older versions, and tests the new one before switching. If the test fails, you stay on the version you had.

Everything else that goes into the build is pinned by checksum. yt-dlp plugins are off, and links are never passed as command-line options.

Alembic connects to the site you're downloading from, to GitHub for yt-dlp updates, and to SponsorBlock if you turn that on. It has no analytics.

## Build it

On a Mac with Xcode 27:

```bash
brew install xcodegen cmake
git clone https://github.com/RatterAU/Alembic.git && cd Alembic
scripts/build-ffmpeg.sh     # about 15 minutes, once
scripts/fetch-engine.sh     # Python and yt-dlp, verified
xcodegen generate
xcodebuild -scheme Alembic -configuration Release -destination 'generic/platform=iOS' \
  CODE_SIGNING_ALLOWED=NO -derivedDataPath build/dd build
scripts/package-ipa.sh build/dd/Build/Products/Release-iphoneos/Alembic.app
```

The engine also runs on the Mac, which is how it's tested. This downloads real videos and checks the results:

```bash
python3 Engine/tests/smoke.py /tmp/alembic-tests
```

If something breaks, [open an issue](https://github.com/RatterAU/Alembic/issues) and paste in the log. To find it, touch and hold the download and choose *Details and log*.

## Licence

[GPL 3.0 or later](LICENSE). Alembic is built on yt-dlp (Unlicense), [FFmpeg](https://ffmpeg.org) (LGPL), [LAME](https://lame.sourceforge.io) (LGPL), [Opus](https://opus-codec.org) (BSD), [Mbed TLS](https://github.com/Mbed-TLS/mbedtls) (Apache 2.0), [Python](https://www.python.org) (PSF), [Mutagen](https://github.com/quodlibet/mutagen) (GPL) and [certifi](https://github.com/certifi/python-certifi) (MPL). The films in the screenshots are [Blender open movies](https://studio.blender.org/films/) (CC BY).
