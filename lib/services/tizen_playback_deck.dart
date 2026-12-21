import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:mornye/services/playback_deck.dart';

/// Plays through the Tizen TV multimedia player, implemented natively in
/// `tizen/TizenAudioPlugin.cs`. One native player per deck, addressed by
/// [playerId]; the native side pushes events back on the same channel.
class TizenPlaybackDeck implements PlaybackDeck {
  TizenPlaybackDeck({required this.playerId}) {
    _decks[playerId] = this;
    _installHandler();
    unawaited(_channel.invokeMethod<void>('create', [playerId]));
  }

  static const MethodChannel _channel = MethodChannel(
    'com.zarz.mornye/tizen_audio',
  );
  static final Map<String, TizenPlaybackDeck> _decks = {};
  static bool _handlerInstalled = false;

  final String playerId;

  static void _installHandler() {
    if (_handlerInstalled) return;
    _handlerInstalled = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method != 'event' || call.arguments is! Map) return;
      final event = call.arguments as Map;
      final deck = _decks[event['playerId']];
      deck?._onNativeEvent(
        event['type']?.toString() ?? '',
        event['value'],
      );
    });
  }

  void _onNativeEvent(String type, Object? value) {
    switch (type) {
      case 'prepared':
        _setState(PlaybackDeckState.paused);
      case 'state':
        final state = '$value'.toLowerCase();
        if (state.contains('playing')) {
          _setState(PlaybackDeckState.playing);
        } else if (state.contains('paused') || state.contains('ready')) {
          _setState(PlaybackDeckState.paused);
        } else if (state.contains('stop') || state.contains('idle')) {
          _setState(PlaybackDeckState.stopped);
        }
      case 'duration':
        final ms = (value as num?)?.toInt() ?? 0;
        if (ms > 0) _duration.add(Duration(milliseconds: ms));
      case 'completed':
        _setState(PlaybackDeckState.completed);
        _complete.add(null);
      case 'error':
        _state.addError(
          PlatformException(code: 'tizen_audio', message: '$value'),
        );
    }
  }

  final _state = StreamController<PlaybackDeckState>.broadcast();
  final _position = StreamController<Duration>.broadcast();
  final _duration = StreamController<Duration>.broadcast();
  final _complete = StreamController<void>.broadcast();

  PlaybackDeckState _current = PlaybackDeckState.stopped;
  Timer? _positionTimer;
  double _volume = 1;
  double _rate = 1;
  bool _disposed = false;

  void _setState(PlaybackDeckState next) {
    _current = next;
    if (!_state.isClosed) _state.add(next);
  }

  Future<void> _invoke(String method, [List<Object?> args = const []]) async {
    if (_disposed) return;
    try {
      await _channel.invokeMethod<Object?>(method, [playerId, ...args]);
    } on PlatformException catch (error) {
      if (!_state.isClosed) _state.addError(error);
    }
  }

  @override
  PlaybackDeckState get state => _current;

  @override
  bool get isDirect => false;

  @override
  PlaybackTempoSupport get tempoSupport => PlaybackTempoSupport.none;

  @override
  bool get needsSourceReload => false;

  @override
  Stream<PlaybackDeckState> get onPlayerStateChanged => _state.stream;

  @override
  Stream<Duration> get onDurationChanged => _duration.stream;

  @override
  Stream<Duration> get onPositionChanged => _position.stream;

  @override
  Stream<void> get onPlayerComplete => _complete.stream;

  @override
  void startPositionUpdates(Duration interval, {bool Function()? wanted}) {
    _positionTimer?.cancel();
    _positionTimer = Timer.periodic(interval, (_) async {
      if (wanted != null && !wanted()) return;
      final position = await getCurrentPosition();
      if (position != null && !_position.isClosed) _position.add(position);
    });
  }

  @override
  Future<void> configureOutput() async {
    // TV output is fixed; the native player follows the system route.
  }

  @override
  Future<void> setVolume(double volume) {
    _volume = volume;
    return _invoke('volume', [volume * playbackOutputVolume.value]);
  }

  @override
  Future<void> setPlaybackRate(double rate) async {
    _rate = rate;
  }

  double get _effectiveRate => _rate * playbackSpeed.value;

  @override
  Future<void> setNetworkSource(String url, {bool arriving = false}) {
    _setState(PlaybackDeckState.stopped);
    return _invoke('setSource', [url, 'network']);
  }

  @override
  Future<void> setFileSource(
    String path, {
    bool preferBitPerfect = false,
    bool directUsb = false,
    bool allowDop = false,
    bool requiresDsd = false,
    bool allowFixedVolume = false,
    bool dapExclusive = false,
    int usbMaxSampleRate = 0,
    bool usbDitherHighPass = false,
  }) {
    _setState(PlaybackDeckState.stopped);
    return _invoke('setSource', [path, 'file']);
  }

  @override
  Future<void> cancelPreparation() async {}

  @override
  Future<void> resume() async {
    await _invoke('play');
    _setState(PlaybackDeckState.playing);
  }

  @override
  Future<void> pause() async {
    await _invoke('pause');
    _setState(PlaybackDeckState.paused);
  }

  @override
  Future<void> seek(Duration position) =>
      _invoke('seek', [position.inMilliseconds]);

  @override
  Future<void> stop() async {
    await _invoke('stop');
    _setState(PlaybackDeckState.stopped);
  }

  @override
  Future<bool> setNextDeck(PlaybackDeck? next) async => false;

  @override
  Future<Duration?> getCurrentPosition() async {
    try {
      final ms = await _channel.invokeMethod<int>('position', [playerId]);
      return ms == null ? null : Duration(milliseconds: ms);
    } on PlatformException {
      // The player may still be preparing; its events report readiness.
      return null;
    }
  }

  @override
  Future<Duration?> getDuration() async {
    try {
      final ms = await _channel.invokeMethod<int>('duration', [playerId]);
      return ms == null || ms <= 0 ? null : Duration(milliseconds: ms);
    } on PlatformException {
      return null;
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _positionTimer?.cancel();
    _decks.remove(playerId);
    await _channel.invokeMethod<void>('dispose', [playerId]).catchError((_) {});
    await _state.close();
    await _position.close();
    await _duration.close();
    await _complete.close();
  }

  // Keeps the analyzer honest about the rate field until the native side
  // supports it (tempoSupport is none).
  @visibleForTesting
  double get effectiveRateForTest => _effectiveRate;
}
