import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The small vocabulary of feedback sounds. Each one maps to a bundled WAV in
/// `android/app/src/main/res/raw/` and is played by the phone's `SoundPool`
/// through a `MethodChannel` — no audio package, no network, and the latency
/// of a system sound rather than a media player.
enum LabSound {
  /// The softest one: swipes that cycle a card, tabs, toggles.
  tick('lw_tick'),

  /// A breakage — a piece of glass set down on the bench.
  broke('lw_broke'),

  /// Something put back on the bench.
  backIn('lw_backin'),

  /// A round (or a single log) written and saved.
  saved('lw_saved'),

  /// Something taken back.
  undo('lw_undo'),

  /// A refused action: nothing left to break, already full, a failed write.
  error('lw_error');

  const LabSound(this.asset);
  final String asset;
}

/// Plays short action sounds.
///
/// Sounds are **on by default** (the user's choice), and off the moment they
/// flip *Action sounds* in Settings. Two more gates are honoured on the phone:
/// the ringer mode (a phone on silent stays silent) and the volume the user
/// set for notification sounds.
///
/// Playing a sound must never be able to break the action that triggered it,
/// so every call here is fire-and-forget and swallows platform errors.
class SoundService {
  SoundService();

  static const _channel = MethodChannel('lab_wizard/sound');

  bool _enabled = true;
  bool _ready = false;

  /// Whether action sounds are switched on. Set from preferences; the phone's
  /// own silent mode is checked natively on each play, not here, so switching
  /// the phone to silent takes effect immediately.
  bool get enabled => _enabled;

  void setEnabled(bool value) => _enabled = value;

  bool get isSupported => !kIsWeb && Platform.isAndroid;

  /// Lets a widget/unit test past the Android-only gate to exercise the
  /// rate limit. Never set in the app.
  @visibleForTesting
  bool debugForceSupported = false;

  Future<void> init() async {
    if (!(isSupported || debugForceSupported) || _ready) return;
    try {
      await _channel.invokeMethod<void>('init');
      _ready = true;
    } catch (_) {
      // A missing platform channel (unit test, preview) just means no sound.
    }
  }

  /// Snapshot of `DateTime.now()` — a field so tests can drive the rate limit
  /// without sleeping.
  @visibleForTesting
  DateTime Function() clock = DateTime.now;

  DateTime? _lastPlayed;

  /// The last sound that actually went to the platform (tests only).
  @visibleForTesting
  String? get lastPlayed => _lastPlayedAsset;
  String? _lastPlayedAsset;

  /// Plays [sound] when sounds are enabled. Rate-limited to one sound every
  /// 60 ms so a fast run of swipes cannot turn into a buzz.
  void play(LabSound sound) {
    if (!_enabled || !(isSupported || debugForceSupported)) return;
    final now = clock();
    if (_lastPlayed != null &&
        now.difference(_lastPlayed!) < const Duration(milliseconds: 60)) {
      return;
    }
    _lastPlayed = now;
    _lastPlayedAsset = sound.asset;
    // Fire and forget: a sound is feedback, never a step in the action.
    if (_ready) {
      unawaited(_safePlay(sound.asset));
    } else {
      unawaited(_initThenPlay(sound.asset));
    }
  }

  Future<void> _initThenPlay(String asset) async {
    await init();
    if (_ready && _enabled) await _safePlay(asset);
  }

  Future<void> _safePlay(String asset) async {
    try {
      await _channel.invokeMethod<void>('play', {'sound': asset});
    } catch (_) {
      // Never let a sound failure surface to the user.
    }
  }
}
