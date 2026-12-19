import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lab_wizard_v2/core/sound/sound_service.dart';

/// The sound service on a test runner: not Android, so nothing is sent to the
/// platform. These tests pin down the gates that decide *whether* a sound is
/// attempted — the switch, the rate limit, the platform channel call — and the
/// bundled files themselves.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('lab_wizard/sound'), null);
  });

  test('sounds are on by default and the switch turns them off', () {
    final service = SoundService();
    expect(service.enabled, isTrue);

    service.setEnabled(false);
    expect(service.enabled, isFalse);

    service.setEnabled(true);
    expect(service.enabled, isTrue);
  });

  test('every sound maps to a bundled WAV in res/raw', () {
    // The Dart enum names the asset; Android needs res/raw/<name>.wav to
    // exist or the SoundPool load fails silently on the phone.
    for (final sound in LabSound.values) {
      final file = File('android/app/src/main/res/raw/${sound.asset}.wav');
      expect(
        file.existsSync(),
        isTrue,
        reason: 'missing android/app/src/main/res/raw/${sound.asset}.wav',
      );
      expect(file.lengthSync(), greaterThan(500), reason: sound.asset);
    }
  });

  test('a disabled service plays nothing', () async {
    final calls = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('lab_wizard/sound'), (
          call,
        ) async {
          calls.add('${call.method}:${call.arguments}');
          return null;
        });
    final service = SoundService()..debugForceSupported = true;
    await service.init();
    calls.clear();

    service.setEnabled(false);
    service.play(LabSound.broke);
    await Future<void>.delayed(Duration.zero);
    expect(calls, isEmpty);
    expect(service.lastPlayed, isNull);
  });

  test('play sends the sound name and is rate-limited to 60 ms', () async {
    final calls = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('lab_wizard/sound'), (
          call,
        ) async {
          calls.add('${call.method}:${call.arguments}');
          return null;
        });
    final service = SoundService()..debugForceSupported = true;
    await service.init();
    expect(calls, ['init:null']);
    calls.clear();

    var now = DateTime(2026, 1, 1, 12);
    service.clock = () => now;

    service.play(LabSound.broke);
    service.play(LabSound.saved);
    await Future<void>.delayed(Duration.zero);
    expect(calls, ['play:{sound: lw_broke}']);
    expect(service.lastPlayed, 'lw_broke');

    now = now.add(const Duration(milliseconds: 61));
    service.play(LabSound.saved);
    await Future<void>.delayed(Duration.zero);
    expect(calls, ['play:{sound: lw_broke}', 'play:{sound: lw_saved}']);
    expect(service.lastPlayed, 'lw_saved');
  });

  test('a missing platform channel is silent, not an error', () async {
    final service = SoundService()..debugForceSupported = true;
    var now = DateTime(2026, 1, 1, 12);
    service.clock = () => now;
    // No mock handler: init() and play() throw MissingPluginException
    // internally and must be swallowed, and the attempt still counts.
    await service.init();
    service.play(LabSound.broke);
    await Future<void>.delayed(Duration.zero);
    expect(service.lastPlayed, 'lw_broke');

    now = now.add(const Duration(milliseconds: 61));
    service.play(LabSound.saved);
    await Future<void>.delayed(Duration.zero);
    expect(service.lastPlayed, 'lw_saved');
  });
}
