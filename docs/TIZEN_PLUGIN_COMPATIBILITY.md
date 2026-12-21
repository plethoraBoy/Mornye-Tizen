# Mornye Tizen Plugin Compatibility Matrix

This document lists every dependency in `pubspec.yaml` and its status for the
Tizen TV port.

Legend:
- **Verified** — builds and runs on Tizen TV
- **Partial** — builds but needs Tizen-specific implementation
- **Unsupported** — no Tizen implementation; needs replacement or isolation
- **N/A** — Dart-only package, works on all platforms

## Core Flutter

| Dependency | Version | Tizen status | Action |
|------------|---------|-------------|--------|
| flutter | sdk | Verified | Flutter-Tizen embedder |
| flutter_localizations | sdk | Verified | Built into Flutter-Tizen |
| intl | ^0.20.3 | N/A | Pure Dart |
| timezone | ^0.11.2 | N/A | Pure Dart |
| unorm_dart | ^0.3.4 | N/A | Pure Dart |

## State management & navigation

| Dependency | Version | Tizen status | Action |
|------------|---------|-------------|--------|
| flutter_riverpod | ^3.5.0 | N/A | Pure Dart |
| go_router | ^18.2.1 | N/A | Pure Dart |

## Storage & persistence

| Dependency | Version | Tizen status | Action |
|------------|---------|-------------|--------|
| shared_preferences | ^2.5.6 | Partial | No `shared_preferences_tizen` version compatible with ^2.5.6. Falls back to web implementation; verify on device. |
| flutter_secure_storage | 10.3.4 | Unsupported | No Tizen implementation available. Secure storage on Tizen needs a native bridge (Tizen secure keystore). |
| path_provider | ^2.1.6 | Partial | No compatible `path_provider_tizen`. Falls back to web implementation; Tizen app directories need native implementation. |
| path_provider_windows | ^2.3.0 | N/A | Windows only, not used on Tizen |
| path | ^1.9.1 | N/A | Pure Dart |
| ffi | ^2.2.0 | Verified | Dart FFI works on Tizen |
| sqflite | ^2.4.7 | Unsupported | No Tizen implementation; Rust backend handles database via FFI |
| sqflite_common_ffi | ^2.4.8 | Verified | FFI-based SQLite, works on Tizen |

## HTTP & network

| Dependency | Version | Tizen status | Action |
|------------|---------|-------------|--------|
| http | ^1.7.0 | N/A | Pure Dart, works on Tizen |
| shelf | ^1.4.3 | N/A | Pure Dart |
| shelf_static | ^1.2.1 | N/A | Pure Dart |
| connectivity_plus | ^7.3.2 | Verified | Dart fallback in `lib/services/tizen_platform.dart` reads `/sys/class/net` (Wi-Fi/Ethernet) with a DNS probe and polls for changes. |
| crypto | ^3.0.8 | N/A | Pure Dart |
| bonsoir | ^7.1.6 | Partial | mDNS/discovery — may not work on Tizen TV; verify |
| archive | ^4.6.0 | N/A | Pure Dart |

## UI Components

| Dependency | Version | Tizen status | Action |
|------------|---------|-------------|--------|
| cached_network_image | ^4.1.1 | Verified | Image loading works on Flutter-Tizen |
| flutter_cache_manager | ^3.6.0 | Verified | Cache works on Tizen |
| liquid_glass_widgets | 1.30.0 | Verified | UI widgets, no platform code |
| cupertino_icons | ^2.0.0 | N/A | Fonts |
| mornye_symbols | path | Verified | Local package |
| volume_controller | ^3.7.1 | Unsupported | System volume control needs Tizen audio manager API |
| dynamic_color | ^2.1.0 | Verified | Pure Dart + Flutter |
| material_ui | ^1.14.0 | Verified | UI widgets |
| cupertino_ui | ^1.1.8 | Verified | UI widgets |
| material_3_expressive | ^1.2.5 | Verified | UI widgets |
| material_color_utilities | 0.13.0 | N/A | Pure Dart |

## Permissions & media

| Dependency | Version | Tizen status | Action |
|------------|---------|-------------|--------|
| permission_handler | ^13.1.1 | Unsupported | No Tizen implementation; Tizen privileges declared in `tizen-manifest.xml` |
| record | ^7.1.2 | Unsupported | Microphone recording not needed on TV; verify if voice search is required |
| file_picker | ^13.6.3 | Unsupported | File picker not applicable to TV; local library via network/storage instead |
| desktop_drop | 0.8.4 | N/A | Desktop only |
| url_launcher | ^6.3.3 | Partial | No compatible `url_launcher_tizen` |

## JSON & utilities

| Dependency | Version | Tizen status | Action |
|------------|---------|-------------|--------|
| json_annotation | ^4.12.0 | N/A | Pure Dart |
| logger | ^2.8.0 | N/A | Pure Dart |

## Audio & video

| Dependency | Version | Tizen status | Action |
|------------|---------|-------------|--------|
| ffmpeg_kit_flutter_new_audio | 4.0.0 | Partial | Bundled for third_party; native audio decoding on Tizen needs verification |
| whisper_ggml_plus | 1.5.2 | Unsupported | Speech recognition not needed for basic TV playback |
| open_filex | ^5.0.0 | Unsupported | File opening not applicable to TV |
| video_player | ^2.14.1 | Partial | No compatible `video_player_tizen` |
| xml | ^7.2.0 | N/A | Pure Dart |
| html | ^0.15.8 | N/A | Pure Dart |
| dart_smb2 | 0.6.0 | Unsupported | SMB client needs native libsmb2 on Tizen |

## Notifications & playback

| Dependency | Version | Tizen status | Action |
|------------|---------|-------------|--------|
| flutter_local_notifications | ^23.2.0 | Unsupported | Notifications not applicable to TV |
| audioplayers | ^6.8.1 | Replaced on Tizen | Tizen TV uses a native engine instead: `tizen/TizenAudioPlugin.cs` (Tizen.Multimedia.Player) driven by `lib/services/tizen_playback_deck.dart`. No compatible `audioplayers_tizen` exists for ^6.8.1. |
| audio_service | path | Partial | Custom fork; needs Tizen platform implementation |
| audio_session | ^0.2.4 | Unsupported | Mobile audio session API; not applicable to TV |
| app_links | ^7.2.2 | Unsupported | Deep links not applicable to TV |
| media_kit | ^1.2.6 | Unsupported | Desktop-only (libmpv); not ported to Tizen |
| media_kit_libs_* | various | N/A | Desktop only |
| audio_service_platform_interface | ^0.1.3 | Partial | Interface only; needs Tizen implementation |
| dbus | ^0.8.1 | Unsupported | Linux D-Bus, not on Tizen |
| smtc_windows | ^1.1.0 | N/A | Windows only |

## Local extensions

| Dependency | Version | Tizen status | Action |
|------------|---------|-------------|--------|
| mornye_discord | path | Unsupported | Discord rich presence not applicable to TV |
| mornye_symbols | path | Verified | Local symbol package |

## Recommendations

1. **Audio playback** — Implement a Tizen-native audio engine using the Tizen media playback API (AVPlay), replacing audioplayers on TV.
2. **Secure storage** — Use Tizen's secure keystore API instead of flutter_secure_storage.
3. **Storage** — Implement path_provider for Tizen using Tizen app directory APIs.
4. **Database** — Continue using the Rust backend via FFI (sqflite replacement).
5. **Volume** — Use Tizen's volume control API instead of volume_controller.
6. **Network** — Implement connectivity_plus for Tizen using Tizen network APIs.
