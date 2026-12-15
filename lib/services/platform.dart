/// Small native helpers (see MainActivity.kt): alternate app icons via
/// activity-aliases, opening links, hiding the app in recents, time zone,
/// and drawing PDF pages as images for on-device reading.
library;

import 'package:flutter/services.dart';

import '../theme.dart';

class PlatformBridge {
  static const MethodChannel _ch = MethodChannel('money_tracker/platform');

  static Future<void> setAppIcon(AppIconId icon) async {
    try {
      await _ch.invokeMethod<void>('setAppIcon', {'icon': icon.name});
    } on PlatformException {
      // Not supported on this platform.
    } on MissingPluginException {
      // Tests / other platforms.
    }
  }

  /// Opens a web link or mailto: in another app. Returns false if nothing can open it.
  static Future<bool> openUrl(String url) async {
    try {
      return await _ch.invokeMethod<bool>('openUrl', {'url': url}) ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Hides the app's content in the recent-apps screen (and blocks screenshots).
  static Future<void> setSecure(bool secure) async {
    try {
      await _ch.invokeMethod<void>('setSecure', {'secure': secure});
    } on PlatformException {
      // ignore
    } on MissingPluginException {
      // ignore
    }
  }

  static Future<String?> timeZone() async {
    try {
      return await _ch.invokeMethod<String>('timeZone');
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  /// Draws each page of the PDF at [path] as a PNG and returns their paths.
  /// Throws [PdfReadError] with a plain message when it can't.
  static Future<List<String>> renderPdf(String path) async {
    try {
      final r = await _ch.invokeMethod<List<Object?>>('renderPdf', {
        'path': path,
      });
      return [for (final p in r ?? const []) p! as String];
    } on PlatformException catch (e) {
      throw PdfReadError(
        e.code == 'locked'
            ? 'This PDF has a password. Open it, save a copy without one, or use a screenshot.'
            : "I couldn't open that PDF. Try a screenshot of the page instead.",
      );
    } on MissingPluginException {
      throw PdfReadError(
        'Reading PDFs works on Android for now. Use a screenshot of the page instead.',
      );
    }
  }
}

class PdfReadError implements Exception {
  PdfReadError(this.message);
  final String message;
  @override
  String toString() => message;
}
