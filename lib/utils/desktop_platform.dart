import 'dart:io' show File, Platform;

/// Set with `--dart-define=MORNYE_MOBILE=true` on Android and iOS release
/// builds so Dart AOT can tree-shake desktop-only dependencies and UI paths.
const bool kMornyeMobileBuild = bool.fromEnvironment('MORNYE_MOBILE');

/// Overrides [isDesktopPlatform] in tests.
bool? debugDesktopPlatformOverride;

/// True on Samsung Tizen. The flutter-tizen embedder reports Linux to
/// dart:io (OS name, TargetPlatform and Platform.isLinux all say Linux),
/// so the OS name alone cannot tell; /etc/os-release carries ID=tizen on
/// Tizen devices. Read once, synchronously, at first use. The unknown-OS
/// arm covers embedders that report something else entirely.
final bool _isTizenOsRelease = _detectTizenOsRelease();

bool _detectTizenOsRelease() {
  try {
    final content = File('/etc/os-release').readAsStringSync().toLowerCase();
    if (content.contains('tizen')) return true;
  } catch (_) {
    // No readable os-release (non-Linux hosts, tests): not Tizen via file.
  }
  return !(Platform.isAndroid ||
      Platform.isIOS ||
      Platform.isWindows ||
      Platform.isMacOS ||
      Platform.isLinux ||
      Platform.isFuchsia);
}

/// True in Samsung Tizen TV builds.
bool get isTizenPlatform => _isTizenOsRelease;

// `flutter test` runs on a desktop host; tests see a mobile app unless they
// opt in through [debugDesktopPlatformOverride]. Tizen reports Linux to
// dart:io, so it must be excluded explicitly or TVs would be classified
// as desktop Linux builds (desktop backend, media_kit deck, file pickers).
final bool _hostIsDesktop =
    !Platform.environment.containsKey('FLUTTER_TEST') &&
    !isTizenPlatform &&
    (Platform.isMacOS || Platform.isWindows || Platform.isLinux);

/// True in Windows, Linux and macOS builds of the app.
bool get isDesktopPlatform => kMornyeMobileBuild
    ? false
    : (debugDesktopPlatformOverride ?? _hostIsDesktop);

/// Whether user-initiated track downloads are offered. Tizen TV runs in
/// streaming-first no-download mode: no download folders, download
/// buttons or download workflows are presented there. Android, iOS and
/// desktop keep full download support.
bool get downloadsOffered => !isTizenPlatform;
