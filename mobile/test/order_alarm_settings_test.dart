import 'package:bfc/core/alarm/order_alarm_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('alarm settings clamp ring timeout and reject unknown tones', () {
    final settings = OrderAlarmSettings.fromMap({
      'is_alarm_enabled': true,
      'sound_key': 'not_a_bell',
      'loop_until_accepted': false,
      'max_ring_seconds': 400,
      'override_silent_mode': false,
    });

    expect(settings.soundKey, 'order_bell');
    expect(settings.loopUntilAccepted, isFalse);
    expect(settings.maxRingSeconds, 120);
    expect(settings.overrideSilentMode, isFalse);
  });
}
