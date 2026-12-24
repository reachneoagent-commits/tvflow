<p align="left">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/header-dark.png">
    <img src="assets/header-light.png" width="600" height="160" alt="TVflow logo and name">
  </picture>
</p>

<p align="center"><b>Stream. Discover. Enjoy.</b> A free, local-first IPTV player for Mac, Windows, Android, Fire TV and Roku.</p>

TVflow plays playlists you add yourself (M3U links, Xtream Codes logins or Stalker portals). It does not include or provide any channels, playlists or content.

## Download

| Platform | Installer |
|---|---|
| macOS (Apple Silicon and Intel) | [DMG](https://github.com/reachneoagent-commits/tvflow/releases/download/v1.4.2/tvflow-1.4.2-macos-universal.dmg) |
| Windows x64 | [Portable zip](https://github.com/reachneoagent-commits/tvflow/releases/download/v1.4.2/tvflow-1.4.2-windows-x64-portable.zip) |
| Android phone, tablet and Android TV | [APK](https://github.com/reachneoagent-commits/tvflow/releases/download/v1.4.2/tvflow-1.4.2-android-universal.apk) |
| Fire TV / Fire Stick | [Zip with install steps](https://github.com/reachneoagent-commits/tvflow/releases/download/v1.4.2/tvflow-1.4.2-firetv.zip) |
| Roku | [Zip with install steps, version 1.4](https://github.com/reachneoagent-commits/tvflow/releases/download/roku-v1.4.0/tvflow-1.4.0-roku.zip) |

On a TV, open the Downloader app and enter `github.com/reachneoagent-commits/tvflow/releases/latest/download/TVflow.apk`. This address always gives the newest version, so attach `TVflow.apk` to every release. After that TVflow offers updates itself.

Roku has its own version number and release. Older versions are on the [Releases page](../../releases). Checksums are in `SHA256SUMS.txt` on each release.

**Android, Android TV and Fire TV, version 1.2.0 or older:** uninstall TVflow once, then install the new version and add your playlist again. Later updates install over it as usual.

The app checks GitHub for a newer version (Settings > About). On Android, Android TV and Fire TV it can download and install it for you; Android asks you to confirm. Mac and Windows tell you when one is available.

## Supported platforms

- **Mac:** Apple silicon and Intel (one universal DMG)
- **Windows:** x64
- **Android:** phones, tablets and Android TV
- **Fire TV** and **Roku**

## Features

- Live TV with channel guide (EPG), movies and series, favorites and custom groups
- Resume where you stopped, watch history
- Playlists and guide refresh automatically
- Sync favorites, groups and history between your devices through a shared folder
- OpenSubtitles search and auto-skip of intros and credits
- Cast to Chromecast, smart TVs (DLNA), Roku and AirPlay devices
- Optional VPN: add your own WireGuard file in Settings > VPN and switch it on or off. Only TVflow uses it (Mac, Windows, Android, Fire TV)
- Built for the remote: full D-pad navigation on TV devices

## Your data

Playlists, logins and history stay on your device. Nothing is uploaded, and there is no account. Add your own playlist the first time you open the app.

## Build from source

Requires [Flutter](https://flutter.dev).

    flutter pub get
    tool/build_vpn.sh macos            # or: android. The VPN; needs Go. Without it the app runs, without a VPN
    flutter build macos --release      # or: windows, apk

The VPN engine is in `vpn/` (Go). `vpn/cmd/testserver` runs a WireGuard server for trying it.

The Roku app is in `roku/` (BrightScript). Brand and UI guidelines are in `brand/`.

## Releases and versions

The version comes from `pubspec.yaml` and is shown in Settings > About. Each release is tagged `vX.Y.Z`.

Before publishing Android, run `tool/check_apk.sh <new.apk> <previous.apk>`: it stops when installed copies could not update themselves to it.
