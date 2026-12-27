import 'package:bonobos_gym/models/user_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('membership plan round-trips through Firestore maps', () {
    const user = GymUserModel(
      uid: 'student-1',
      email: 'student@example.com',
      displayName: 'Camila Alumna',
      membershipPlan: 'Plan mensual',
    );

    final restored = GymUserModel.fromMap(user.toMap());

    expect(restored.membershipPlan, 'Plan mensual');
  });

  test('membership plan can be cleared', () {
    const user = GymUserModel(
      uid: 'student-1',
      email: 'student@example.com',
      displayName: 'Camila Alumna',
      membershipPlan: 'Plan mensual',
    );

    expect(user.copyWith(clearMembershipPlan: true).membershipPlan, isNull);
  });
}
