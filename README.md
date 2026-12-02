# Mochy for iPhone

An unofficial, free native iOS port of [Mochy Music by realidkroo](https://github.com/realidkroo/mochy-music). The iOS preview uses SwiftUI and AVFoundation and targets iPhone with iOS 17 or later.

## Build and install

The **Build Mochy for iPhone** workflow builds an arm64 iOS app and uploads an IPA. Extract `Mochy.ipa` from the workflow artifact and use [Sideloadly](https://sideloadly.io/) on Windows to sign and install it with your Apple ID. For a local build on a Mac with Xcode and XcodeGen, run `bash Scripts/build-ipa.sh`.

## Status

The iPhone app follows Mochy's 8.5.2 Android streaming flow. Home and Explore load live music shelves. Search spans one catalog with track, album, artist, playlist and video results. Playback resolves a stream in the background and can continue with radio. It also includes playlists, likes, listening activity, offline listening, background playback configuration, AirPlay, and synced lyrics. The [Android port audit](ANDROID-PORT-AUDIT.md) documents the rest of the parity work.

## Credits

The original Mochy Music project by realidkroo is the source of the feature design, application artwork and provider behavior. Mochy derives from ViviMusic and Metrolist. All project credits and attribution from the supplied Android snapshot are in [UPSTREAM.md](UPSTREAM.md). This project is distributed under [GPL-3.0](LICENSE). This iOS work was developed with Codex.
