import 'package:bonobos_gym/services/rest_timer_countdown.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('calculates remaining time from the deadline after background time', () {
    final start = DateTime(2026, 12, 17, 12);
    final deadline = start.add(const Duration(seconds: 120));

    expect(
      RestTimerCountdown.secondsRemaining(
        deadline,
        start.add(const Duration(seconds: 45)),
      ),
      75,
    );
    expect(
      RestTimerCountdown.secondsRemaining(
        deadline,
        start.add(const Duration(seconds: 121)),
      ),
      0,
    );
  });

  test('rounds a partial second up so the countdown does not finish early', () {
    final now = DateTime(2026, 12, 17, 12);

    expect(
      RestTimerCountdown.secondsRemaining(
        now.add(const Duration(milliseconds: 100)),
        now,
      ),
      1,
    );
  });
}
