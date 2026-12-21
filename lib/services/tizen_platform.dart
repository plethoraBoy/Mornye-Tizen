import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:ffi/ffi.dart';
import 'package:connectivity_plus_platform_interface/connectivity_plus_platform_interface.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:shared_preferences_platform_interface/types.dart';

/// Installs Dart-side fallbacks for plugins that have no Tizen platform
/// package compatible with Mornye's versions (shared_preferences,
/// path_provider). On every other platform this is a no-op and the native
/// implementations are used.
Future<void> installTizenPlatformFallbacks() async {
  if (!isTizenPlatform) return;
  final base = _tizenDataDir = await _resolveTizenDataDir();
  debugPrint(
    '[Tizen] fallbacks: os=${Platform.operatingSystem} '
    'home=${Platform.environment['HOME']} '
    'xdgData=${Platform.environment['XDG_DATA_HOME']} '
    'current=${Directory.current.path} base=$base',
  );
  PathProviderPlatform.instance = _TizenPathProvider(base);
  SharedPreferencesStorePlatform.instance = _FileSharedPreferencesStore(
    File(p.join(base, 'shared_preferences.json')),
  );
  FlutterSecureStoragePlatform.instance = _FileSecureStorage(
    File(p.join(base, 'secure_storage.json')),
  );
  ConnectivityPlatform.instance = _TizenConnectivity();
}

/// Marks the Tizen build on screen so a screenshot identifies it.
const String tizenBuildMarker = 'tizen-2026-12-22-b';
const String tizenTargetArch = String.fromEnvironment(
  'TIZEN_TARGET_ARCH',
  defaultValue: 'not embedded',
);

const String _tizenPackageId = 'com.zarz.mornye';

/// The data directory chosen by [installTizenPlatformFallbacks].
String? _tizenDataDir;

/// Where Tizen may install the package's native libraries. Tizen 10 installs
/// under `/opt/usr/apps`; `/opt/usr/globalapps` is the other layout older or
/// shared packages use. Only one of them exists on a given device.
const List<String> _tizenLibDirs = [
  '/opt/usr/apps/$_tizenPackageId/lib',
  '/opt/usr/globalapps/$_tizenPackageId/lib',
];

/// The library directory this install actually uses, or null when neither
/// candidate exists (a broken or not-yet-installed package).
String? _installedLibDir() {
  for (final dir in _tizenLibDirs) {
    if (Directory(dir).existsSync()) return dir;
  }
  return null;
}

/// Opens the SQLite library the app's databases need and looks up a symbol.
/// The direct dlopen probe preserves the loader's own error message, which
/// Dart's DynamicLibrary.open can reduce to an unhelpful "internal error".
/// Returns null when the library loads, or a diagnostic report otherwise.
Future<String?> probeTizenSqlite() async {
  final path = p.join(_installedLibDir() ?? _tizenLibDirs.first, 'libsqlite3.so');
  try {
    final nativeLoaderError = _nativeDlopenError(path);
    if (nativeLoaderError != null) {
      throw StateError('native dlopen: $nativeLoaderError');
    }
    final library = DynamicLibrary.open(path);
    library.lookup('sqlite3_initialize');
    return null;
  } catch (error) {
    final lines = <String>[
      'build: $tizenBuildMarker',
      'targetArch: $tizenTargetArch',
      'could not load SQLite from',
      path,
      '',
      '$error',
      '',
    ];
    lines.addAll(await _collectNativeDiagnostics(_tizenDataDir ?? ''));
    return lines.join('\n');
  }
}

typedef _DlopenNative = Pointer<Void> Function(Pointer<Utf8>, Int32);
typedef _DlopenDart = Pointer<Void> Function(Pointer<Utf8>, int);
typedef _DlerrorNative = Pointer<Utf8> Function();
typedef _DlerrorDart = Pointer<Utf8> Function();
typedef _DlcloseNative = Int32 Function(Pointer<Void>);
typedef _DlcloseDart = int Function(Pointer<Void>);

/// Calls libc's loader directly so its error string is captured before it can
/// be consumed by another FFI call. A null result means dlopen succeeded.
String? _nativeDlopenError(String path) {
  Pointer<Utf8>? nativePath;
  try {
    final process = DynamicLibrary.process();
    final dlopen = process.lookupFunction<_DlopenNative, _DlopenDart>(
      'dlopen',
    );
    final dlerror = process.lookupFunction<_DlerrorNative, _DlerrorDart>(
      'dlerror',
    );
    final dlclose = process.lookupFunction<_DlcloseNative, _DlcloseDart>(
      'dlclose',
    );
    nativePath = path.toNativeUtf8();
    final handle = dlopen(nativePath, 2); // RTLD_NOW
    if (handle.address == 0) {
      final error = dlerror();
      return error.address == 0
          ? 'dlopen returned NULL without a loader error'
          : error.toDartString();
    }
    dlclose(handle);
    return null;
  } catch (_) {
    // The Tizen runtime may not export loader entry points through the
    // process handle. In that case let DynamicLibrary.open perform the
    // authoritative load attempt and report its own error.
    return null;
  } finally {
    if (nativePath != null) calloc.free(nativePath);
  }
}

/// Reports the ELF class and machine encoded in a native shared library.
/// This is read directly from the file and does not attempt to load it.
Future<String> _elfSummary(String path) async {
  final file = File(path);
  if (!await file.exists()) return 'missing';
  RandomAccessFile? handle;
  try {
    handle = await file.open();
    final bytes = await handle.read(64);
    if (bytes.length < 20 ||
        bytes[0] != 0x7f ||
        bytes[1] != 0x45 ||
        bytes[2] != 0x4c ||
        bytes[3] != 0x46) {
      return 'not an ELF file (${await file.length()} bytes)';
    }
    final elfClass = switch (bytes[4]) {
      1 => 'ELF32',
      2 => 'ELF64',
      _ => 'unknown ELF class ${bytes[4]}',
    };
    final littleEndian = bytes[5] == 1;
    final machine = littleEndian
        ? bytes[18] | (bytes[19] << 8)
        : (bytes[18] << 8) | bytes[19];
    final machineName = switch (machine) {
      3 => 'x86',
      40 => 'ARM',
      62 => 'x86_64',
      183 => 'AArch64',
      _ => 'machine $machine',
    };
    return '$elfClass $machineName (${await file.length()} bytes)';
  } catch (error) {
    return 'ELF read failed: $error';
  } finally {
    await handle?.close();
  }
}

/// Checks whether the libraries the app needs can be opened from the
/// installed package directory, and lists their ELF identities.
Future<List<String>> _collectNativeDiagnostics(String dataDir) async {
  final lines = <String>[
    'resolvedExecutable=${Platform.resolvedExecutable}',
    'operatingSystem=${Platform.operatingSystem}',
    'operatingSystemVersion=${Platform.operatingSystemVersion}',
    'dart=${Platform.version}',
    'targetArch=$tizenTargetArch',
    'LD_LIBRARY_PATH=${Platform.environment['LD_LIBRARY_PATH'] ?? '(unset)'}',
  ];
  final libDir = _installedLibDir();
  for (final dir in _tizenLibDirs) {
    if (dir != libDir) {
      lines.add('$dir: not installed here');
      continue;
    }
    try {
      final entries = Directory(dir)
          .listSync()
          .map((e) => p.basename(e.path))
          .join(', ');
      lines.add('$dir: [$entries]');
    } catch (error) {
      lines.add('$dir: $error');
    }
  }
  for (final name in ['libsqlite3.so', 'libmornye_desktop.so']) {
    if (libDir == null) {
      lines.add('$name: package directory not found');
      continue;
    }
    final path = p.join(libDir, name);
    final exists = File(path).existsSync();
    final elf = await _elfSummary(path);
    var opened = 'skipped';
    if (exists) {
      try {
        final library = DynamicLibrary.open(path);
        if (name == 'libsqlite3.so') {
          library.lookup('sqlite3_initialize');
        }
        opened = 'opened';
      } catch (error) {
        final loaderError = _nativeDlopenError(path);
        opened = 'failed: $error';
        if (loaderError != null) opened += ' | dlerror=$loaderError';
      }
    }
    lines.add('$name exists=$exists elf=$elf $opened');
  }
  lines.add('dataDir=$dataDir');
  return lines;
}

/// The app's package ID from tizen/tizen-manifest.xml.
const String _tizenAppId = 'com.zarz.mornye';

/// Finds a writable, persistent data directory. Tizen sandboxes apps away
/// from $HOME (measured: Permission denied), so candidates are probed with
/// a real create/write/delete cycle, persistent locations first and the
/// volatile temp directory last.
Future<String> _resolveTizenDataDir() async {
  final xdgData = Platform.environment['XDG_DATA_HOME'];
  final candidates = <String>[
    '/home/owner/share/data/$_tizenAppId',
    if (xdgData != null && xdgData.isNotEmpty) p.join(xdgData, _tizenAppId),
    '/home/owner/share/data',
    p.join(Directory.systemTemp.path, 'mornye_tizen'),
  ];
  for (final candidate in candidates) {
    if (await _isWritableDir(candidate)) return candidate;
  }
  return candidates.last;
}

Future<bool> _isWritableDir(String path) async {
  final dir = Directory(path);
  final probe = File(p.join(path, '.mornye_write_test'));
  try {
    await dir.create(recursive: true);
    await probe.writeAsString('ok', flush: true);
    await probe.delete();
    return true;
  } catch (_) {
    return false;
  }
}

Future<Directory> _ensureDir(String path) async {
  final dir = Directory(path);
  try {
    await dir.create(recursive: true);
  } catch (_) {
    // A caller that needs the directory will surface a clearer error.
  }
  return dir;
}

/// path_provider fallback backed by fixed app directories.
class _TizenPathProvider extends PathProviderPlatform {
  _TizenPathProvider(this._base);

  final String _base;

  String get _cache => p.join(_base, 'cache');
  String get _downloads => p.join(_base, 'downloads');

  @override
  Future<String?> getTemporaryPath() async => Directory.systemTemp.path;

  @override
  Future<String?> getApplicationSupportPath() async =>
      (await _ensureDir(_base)).path;

  @override
  Future<String?> getLibraryPath() async => (await _ensureDir(_base)).path;

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      (await _ensureDir(_base)).path;

  @override
  Future<String?> getApplicationCachePath() async =>
      (await _ensureDir(_cache)).path;

  @override
  Future<String?> getExternalStoragePath() async =>
      (await _ensureDir(_base)).path;

  @override
  Future<List<String>?> getExternalCachePaths() async =>
      [(await _ensureDir(_cache)).path];

  @override
  Future<List<String>?> getExternalStoragePaths({
    StorageDirectory? type,
  }) async => [(await _ensureDir(_base)).path];

  @override
  Future<String?> getDownloadsPath() async =>
      (await _ensureDir(_downloads)).path;
}

/// shared_preferences store persisted as a single JSON file. Values are
/// bools, ints, doubles, strings and string lists, all of which JSON
/// round-trips (string lists come back as a dynamic list and are
/// converted on read).
class _FileSharedPreferencesStore extends SharedPreferencesStorePlatform {
  _FileSharedPreferencesStore(this._file);

  final File _file;
  static const String _defaultPrefix = 'flutter.';

  Map<String, Object?>? _cache;
  Future<void> _saveChain = Future<void>.value();

  Future<Map<String, Object?>> _load() async {
    final cache = _cache;
    if (cache != null) return cache;
    final loaded = <String, Object?>{};
    try {
      final decoded = jsonDecode(await _file.readAsString());
      if (decoded is Map) {
        decoded.forEach((key, value) {
          loaded['$key'] = _fromJsonValue(value);
        });
      }
    } catch (_) {
      // Missing or corrupt file: start empty, like a fresh install.
    }
    return _cache = loaded;
  }

  Future<bool> _persist() {
    final snapshot = Map<String, Object?>.from(_cache ?? const {});
    _saveChain = _saveChain.then((_) async {
      try {
        await _file.parent.create(recursive: true);
        await _file.writeAsString(jsonEncode(snapshot));
      } catch (_) {
        // Persistence is best-effort; the in-memory cache stays
        // authoritative for this run if the disk write fails.
      }
    });
    return _saveChain.then((_) => true);
  }

  static Object? _fromJsonValue(Object? value) {
    if (value is List && value.every((e) => e is String)) {
      return List<String>.from(value);
    }
    return value;
  }

  Map<String, Object> _filtered(PreferencesFilter filter) {
    final result = <String, Object>{};
    for (final entry in (_cache ?? const <String, Object?>{}).entries) {
      if (!entry.key.startsWith(filter.prefix)) continue;
      if (filter.allowList != null && !filter.allowList!.contains(entry.key)) {
        continue;
      }
      final value = entry.value;
      if (value != null) result[entry.key] = value;
    }
    return result;
  }

  @override
  Future<Map<String, Object>> getAll() async {
    await _load();
    return _filtered(PreferencesFilter(prefix: _defaultPrefix));
  }

  @override
  Future<Map<String, Object>> getAllWithParameters(
    GetAllParameters parameters,
  ) async {
    await _load();
    return _filtered(parameters.filter);
  }

  @override
  Future<Map<String, Object>> getAllWithPrefix(String prefix) =>
      getAllWithParameters(
        GetAllParameters(filter: PreferencesFilter(prefix: prefix)),
      );

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    final cache = await _load();
    cache[key] = value;
    return _persist();
  }

  @override
  Future<bool> remove(String key) async {
    final cache = await _load();
    cache.remove(key);
    return _persist();
  }

  @override
  Future<bool> clear() => clearWithParameters(
    ClearParameters(filter: PreferencesFilter(prefix: _defaultPrefix)),
  );

  @override
  Future<bool> clearWithPrefix(String prefix) =>
      clearWithParameters(
        ClearParameters(filter: PreferencesFilter(prefix: prefix)),
      );

  @override
  Future<bool> clearWithParameters(ClearParameters parameters) async {
    final cache = await _load();
    final filter = parameters.filter;
    cache.removeWhere(
      (key, _) =>
          key.startsWith(filter.prefix) &&
          (filter.allowList == null || filter.allowList!.contains(key)),
    );
    return _persist();
  }
}

/// flutter_secure_storage fallback persisted as a JSON file in the app's
/// private data directory. There is no Tizen credential-manager plugin
/// compatible with Mornye's pinned flutter_secure_storage yet, so values
/// sit in an app-private file (readable only by this app under the Tizen
/// sandbox) instead of the system keystore. Revisit when a native
/// implementation lands; the file format is private to this class.
class _FileSecureStorage extends FlutterSecureStoragePlatform {
  _FileSecureStorage(this._file);

  final File _file;

  Map<String, String>? _cache;
  Future<void> _saveChain = Future<void>.value();

  Future<Map<String, String>> _load() async {
    final cache = _cache;
    if (cache != null) return cache;
    final loaded = <String, String>{};
    try {
      final decoded = jsonDecode(await _file.readAsString());
      if (decoded is Map) {
        decoded.forEach((key, value) {
          if (value is String) loaded['$key'] = value;
        });
      }
    } catch (_) {
      // Missing or corrupt file: start empty, like a fresh install.
    }
    return _cache = loaded;
  }

  Future<void> _persist() {
    final snapshot = Map<String, String>.from(_cache ?? const {});
    _saveChain = _saveChain.then((_) async {
      try {
        await _file.parent.create(recursive: true);
        await _file.writeAsString(jsonEncode(snapshot));
      } catch (_) {
        // Best-effort, matching the preferences store above.
      }
    });
    return _saveChain;
  }

  @override
  Future<String?> read({
    required String key,
    required Map<String, String> options,
  }) async => (await _load())[key];

  @override
  Future<void> write({
    required String key,
    required String value,
    required Map<String, String> options,
  }) async {
    final cache = await _load();
    cache[key] = value;
    await _persist();
  }

  @override
  Future<bool> containsKey({
    required String key,
    required Map<String, String> options,
  }) async => (await _load()).containsKey(key);

  @override
  Future<void> delete({
    required String key,
    required Map<String, String> options,
  }) async {
    final cache = await _load();
    cache.remove(key);
    await _persist();
  }

  @override
  Future<Map<String, String>> readAll({
    required Map<String, String> options,
  }) async => Map<String, String>.from(await _load());

  @override
  Future<void> deleteAll({required Map<String, String> options}) async {
    final cache = await _load();
    cache.clear();
    await _persist();
  }
}

/// connectivity_plus fallback for Tizen, which has no platform package.
/// Reads the link state of the network interfaces from /sys/class/net
/// (Wi-Fi when the interface is wlan*, Ethernet otherwise) and falls back
/// to a DNS reachability probe when no interface state is readable.
class _TizenConnectivity extends ConnectivityPlatform {
  static const Duration _probeTimeout = Duration(seconds: 3);

  static Future<bool> _reachable() async {
    try {
      final lookup = InternetAddress.lookup('example.com');
      final addresses = await lookup.timeout(_probeTimeout);
      return addresses.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  static Future<List<ConnectivityResult>> _check() async {
    final results = <ConnectivityResult>{};
    try {
      for (final entity in Directory('/sys/class/net').listSync()) {
        final name = p.basename(entity.path);
        if (name == 'lo') continue;
        try {
          final state = File(
            p.join(entity.path, 'operstate'),
          ).readAsStringSync().trim();
          if (state != 'up') continue;
          results.add(
            name.startsWith('wlan')
                ? ConnectivityResult.wifi
                : ConnectivityResult.ethernet,
          );
        } catch (_) {
          // Interface without readable state: skip it.
        }
      }
    } catch (_) {
      // No /sys/class/net: fall through to the reachability probe.
    }
    if (results.isEmpty && await _reachable()) {
      results.add(ConnectivityResult.other);
    }
    return results.isEmpty
        ? const [ConnectivityResult.none]
        : List<ConnectivityResult>.unmodifiable(results);
  }

  @override
  Future<List<ConnectivityResult>> checkConnectivity() => _check();

  @override
  Stream<List<ConnectivityResult>> get onConnectivityChanged =>
      Stream<List<ConnectivityResult>>.multi((listener) {
        var cancelled = false;
        var checking = false;
        List<ConnectivityResult>? previous;

        Future<void> check() async {
          if (cancelled || checking) return;
          checking = true;
          try {
            final current = await _check();
            if (cancelled) return;
            if (previous == null ||
                previous!.length != current.length ||
                !previous!.toSet().containsAll(current)) {
              previous = current;
              listener.add(current);
            }
          } finally {
            checking = false;
          }
        }

        final timer = Timer.periodic(
          const Duration(seconds: 5),
          (_) => check(),
        );
        listener.onCancel = () {
          cancelled = true;
          timer.cancel();
        };
        check();
      }, isBroadcast: true);
}
