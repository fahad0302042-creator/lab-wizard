import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lab_wizard_v2/core/error_text.dart';
import 'package:lab_wizard_v2/core/notifications/notification_service.dart';

void main() {
  test('notification ids are stable and avoid the daily reminder id', () {
    final id = stableNotificationId('item-123');
    expect(id, stableNotificationId('item-123'));
    expect(id, greaterThanOrEqualTo(1000));
    expect(id, lessThanOrEqualTo(80999));
    expect(stableNotificationId('item-124'), isNot(id));
  });

  test('connectivity errors are recognised by type', () {
    expect(isConnectivityError(SocketException('lost')), isTrue);
    expect(isConnectivityError(TimeoutException('late')), isTrue);
    expect(isConnectivityError(StateError('refused')), isFalse);
  });
}
