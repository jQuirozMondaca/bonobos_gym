import 'package:bonobos_gym/core/constants/gym_schedule.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('booking capacity is limited to twelve people per block', () {
    expect(GymSchedule.maxCapacityPerBlock, 12);
    expect(GymSchedule.hasAvailableSpot(currentReservedCount: 11), isTrue);
    expect(GymSchedule.hasAvailableSpot(currentReservedCount: 12), isFalse);
  });
}
