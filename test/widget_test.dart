import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bonobos_gym/main.dart';
import 'package:bonobos_gym/models/user_model.dart';
import 'package:bonobos_gym/services/auth_service.dart';
import 'package:bonobos_gym/services/gym_data_service.dart';
import 'package:bonobos_gym/services/local_storage_service.dart';

class _TestLocalStorageService extends LocalStorageService {
  @override
  GymUserModel? getCachedUser() => null;
}

void main() {
  testWidgets('BonobosGymApp renders smoke test', (WidgetTester tester) async {
    final localStorage = _TestLocalStorageService();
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
    expect(find.textContaining('No se pudo iniciar Firebase'), findsOneWidget);
  });
}
