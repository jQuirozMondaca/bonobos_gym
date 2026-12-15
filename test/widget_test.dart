import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bonobos_gym/main.dart';
import 'package:bonobos_gym/services/auth_service.dart';
import 'package:bonobos_gym/services/gym_data_service.dart';
import 'package:bonobos_gym/services/local_storage_service.dart';

void main() {
  testWidgets('BonobosGymApp renders smoke test', (WidgetTester tester) async {
    final localStorage = LocalStorageService();
    final authService = AuthService(localStorage);
    final gymDataService = GymDataService(localStorage);

    await tester.pumpWidget(
      BonobosGymApp(
        firebaseReady: false,
        localStorage: localStorage,
        authService: authService,
        gymDataService: gymDataService,
      ),
    );

    expect(find.byType(MaterialApp), findsOneWidget);
  });
}
