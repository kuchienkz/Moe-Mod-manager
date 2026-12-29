# Moe Mod Manager

Mod manager for 3DMigoto/XXMI games (Genshin Impact, Zenless Zone Zero).
Windows desktop app plus a remote for Android and the browser that works over
LAN and queues changes while the PC is away.

## Download

The Windows app is on the [Releases page](https://github.com/kuchienkz/Moe-Mod-manager/releases/latest):
unpack the zip into a folder of its own and start `moe_desktop.exe`. It needs
64-bit Windows 10 or 11. The browser remote is included; to use it, turn on
"Web remote" under Settings, Phone and browsers.

## Layout

| Path | What |
|---|---|
| `apps/desktop` | Flutter, Windows. Owns the Mods folders. |
| `apps/mobile` | Flutter, Android and web. Remote control. Also builds for Windows to test the link on one PC. |
| `packages/moe_core` | Pure Dart: games, mods, 3DMigoto ini reader, in-game menus. |
| `packages/moe_library` | Desktop only: scanner, enable/disable with undo journal, installer, duplicates, folder watcher. |
| `packages/moe_preview` | Desktop only: draws pictures of mods from their own files. |
| `packages/moe_sources` | Mod sources: browse, download, update checks. GameBanana is the first. |
| `packages/moe_sync` | LAN link. Desktop server and pairing, client for the phone and the browser. |
| `packages/moe_protocol` | Pure Dart: desktop <-> mobile messages and commands. |
| `packages/moe_ui` | Flutter widgets both apps share: theme, icons, mod card, pickers. |

## Commands

```sh
flutter pub get                              # whole workspace
dart analyze .
(cd packages/moe_core && dart test)
(cd packages/moe_protocol && dart test)
(cd packages/moe_library && dart test)
(cd packages/moe_sync && dart test)
(cd apps/desktop && flutter run -d windows)
(cd apps/mobile && flutter run)              # Android device or emulator
(cd apps/mobile && flutter run -d windows)   # phone app on the PC, paste the pairing link
```

## Builds

Release builds are shortcuts in the root `pubspec.yaml` (`scripts:`), run with
[rps](https://pub.dev/packages/rps). rps is a dev dependency, so `flutter pub get`
installs it; nothing else to set up. Run from the repo root:

```sh
dart run rps build web       # apps/mobile -> build/web (base href /web/, no CDN)
dart run rps build apk       # apps/mobile -> Android APK
dart run rps build windows   # apps/desktop -> Windows app
dart run rps build all       # all three in that order; stops at the first failure
dart run rps ls              # list every shortcut
```

`build windows` (and so `build all`) needs a Windows PC with Visual Studio's
C++ tools; `build apk` needs the Android SDK. Optional: `dart pub global activate rps`
lets you type `rps build all` instead of `dart run rps build all`.

To add a shortcut, add it under `scripts:` in the root `pubspec.yaml`. Use `;` between
commands, not `&&`: on Windows rps runs scripts in Windows PowerShell 5.1, which
has no `&&`.

## Privacy and terms

[Privacy policy](docs/PRIVACY.md) of the Android app, and the [terms of service](docs/TOS.md).

## License

Copyright (C) 2026 Kuchienkz. Licensed under the GNU General Public License,
version 3 ([LICENSE](LICENSE)): you may use, change and share it, also for money,
but what you share must stay under the same license, with its source code.

The Inter font in `packages/moe_ui/fonts` has its own license, the
[SIL Open Font License](packages/moe_ui/fonts/OFL.txt).
