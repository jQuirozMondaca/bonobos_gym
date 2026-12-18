import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bonobos_gym/main.dart';
import 'package:bonobos_gym/models/user_model.dart';
import 'package:bonobos_gym/services/auth_service.dart';
import 'package:bonobos_gym/services/chile_holiday_service.dart';
import 'package:bonobos_gym/services/gym_data_service.dart';
import 'package:bonobos_gym/services/local_storage_service.dart';
import 'package:bonobos_gym/services/rest_timer_notification_service.dart';
import 'package:bonobos_gym/widgets/brand_widgets.dart';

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
        authService: authService,
        gymDataService: gymDataService,
        holidayService: ChileHolidayService(localStorage),
        timerNotificationService: RestTimerNotificationService(),
      ),
    );

    expect(find.byType(MaterialApp), findsOneWidget);
    expect(find.textContaining('No se pudo iniciar Firebase'), findsOneWidget);
  });

  testWidgets('BonobosLogoBadge loads the provided logo asset', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: Center(child: BonobosLogoBadge(size: 96))),
    );
    await tester.pumpAndSettle();

    expect(find.byType(Image), findsOneWidget);
  });
}
