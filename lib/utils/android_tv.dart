import 'dart:io' show Platform;

import 'package:flutter/services.dart';
import 'package:mornye/utils/desktop_platform.dart';

bool? debugAndroidTvOverride;
bool _isAndroidTv = false;

bool get isAndroidTv => debugAndroidTvOverride ?? _isAndroidTv;

/// True on TV form factors: Android TV and Samsung Tizen TV. TV surfaces
/// (remote navigation, no folder pickers, TV shell layout) key off this.
bool get isTvPlatform => isAndroidTv || isTizenPlatform;

/// Resolve before the first frame so TV never mounts the portrait phone UI.
Future<void> initializeAndroidTv() async {
  if (!Platform.isAndroid) return;
  _isAndroidTv =
      await const MethodChannel(
        'com.zarz.mornye/backend',
      ).invokeMethod<bool>('isAndroidTv') ??
      false;
}
