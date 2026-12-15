/// Optional app lock: fingerprint or face, with the phone's PIN as fallback.
library;

import 'package:flutter/foundation.dart';
import 'package:local_auth/local_auth.dart';

/// Asks the phone to confirm it's the owner.
abstract class Authenticator {
  Future<bool> isSupported();
  Future<bool> authenticate(String reason);
}

class DeviceAuthenticator implements Authenticator {
  final LocalAuthentication _auth = LocalAuthentication();
  @override
  Future<bool> isSupported() async {
    try {
      return await _auth.isDeviceSupported();
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> authenticate(String reason) async {
    try {
      // biometricOnly: false → fingerprint/face, or the phone's PIN/pattern.
      return await _auth.authenticate(
        localizedReason: reason,
        persistAcrossBackgrounding: true,
      );
    } catch (_) {
      return false;
    }
  }
}

/// Tracks whether the app content should be hidden behind the lock.
class AppLockController extends ChangeNotifier {
  AppLockController(this._auth);
  final Authenticator _auth;

  bool _enabled = false;
  bool _locked = false;
  bool _authenticating = false;

  bool get enabled => _enabled;
  bool get locked => _enabled && _locked;

  /// Called at launch with the saved setting: starts locked if enabled.
  void load({required bool enabled}) {
    _enabled = enabled;
    _locked = enabled;
    notifyListeners();
  }

  /// The app went to the background.
  void onBackground() {
    if (_enabled && !_authenticating) {
      _locked = true;
      notifyListeners();
    }
  }

  Future<bool> unlock() async {
    if (!locked) return true;
    if (_authenticating) return false;
    _authenticating = true;
    try {
      final ok = await _auth.authenticate('Unlock Money Tracker');
      if (ok) {
        _locked = false;
        notifyListeners();
      }
      return ok;
    } finally {
      _authenticating = false;
    }
  }

  /// Turning the lock on asks for the fingerprint/PIN first, so the owner
  /// can't lock themselves out with a method that doesn't work.
  Future<bool> setEnabled(bool on) async {
    if (on) {
      if (!await _auth.isSupported()) return false;
      _authenticating = true;
      try {
        if (!await _auth.authenticate('Turn on the app lock')) return false;
      } finally {
        _authenticating = false;
      }
    }
    _enabled = on;
    _locked = false;
    notifyListeners();
    return true;
  }
}
