import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:material_ui/material_ui.dart';

import 'core/theme/app_theme.dart';
import 'firebase_options.dart';
import 'models/user_model.dart';
import 'screens/admin_home_screen.dart';
import 'screens/login_screen.dart';
import 'screens/student_home_screen.dart';
import 'services/auth_service.dart';
import 'services/chile_holiday_service.dart';
import 'services/gym_data_service.dart';
import 'services/local_storage_service.dart';
import 'services/push_notification_service.dart';
import 'services/rest_timer_notification_service.dart';

/// Punto de entrada principal de Bonobos Gym para web, iOS y Android.
Future<void> main() async {
  // Asegura que los bindings del motor Flutter estén listos antes de inicializar servicios.
  WidgetsFlutterBinding.ensureInitialized();

  // 1. Inicializa almacenamiento local en el equipo móvil (Hive).
  final localStorage = LocalStorageService();
  await localStorage.init();

  // 2. Inicializa Firebase con las opciones generadas para cada plataforma.
  bool firebaseReady = true;
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  } catch (error, stackTrace) {
    firebaseReady = false;
    debugPrint('No se pudo inicializar Firebase: $error');
    debugPrintStack(stackTrace: stackTrace);
  }

  final authService = AuthService(localStorage);
  final gymDataService = GymDataService(localStorage);
  final holidayService = ChileHolidayService(localStorage);
  final timerNotificationService = RestTimerNotificationService();
  final pushNotificationService = PushNotificationService();

  runApp(
    BonobosGymApp(
      firebaseReady: firebaseReady,
      authService: authService,
      gymDataService: gymDataService,
      holidayService: holidayService,
      timerNotificationService: timerNotificationService,
      pushNotificationService: pushNotificationService,
    ),
  );
}

class BonobosGymApp extends StatelessWidget {
  final bool firebaseReady;
  final AuthService authService;
  final GymDataService gymDataService;
  final ChileHolidayService holidayService;
  final RestTimerNotificationService timerNotificationService;
  final PushNotificationService? pushNotificationService;

  const BonobosGymApp({
    super.key,
    required this.firebaseReady,
    required this.authService,
    required this.gymDataService,
    required this.holidayService,
    required this.timerNotificationService,
    this.pushNotificationService,
  });

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Bonobos Gym',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.darkTheme,
      locale: const Locale('es', '419'),
      supportedLocales: const [Locale('es', '419')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: _buildRootScreen(),
    );
  }

  Widget _buildRootScreen() {
    if (!firebaseReady) {
      return const Scaffold(
        body: Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'No se pudo iniciar Firebase. Revisa las opciones de lib/firebase_options.dart y la configuración de esta plataforma.',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }

    return StreamBuilder<User?>(
      stream: authService.authStateChanges,
      builder: (context, snapshot) {
        final firebaseUser = snapshot.data;

        if (snapshot.hasError) {
          return const Scaffold(
            body: Center(
              child: Text('No se pudo comprobar la sesión de Firebase.'),
            ),
          );
        }

        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }

        // El rol se obtiene del perfil remoto para reflejar cambios recientes.
        if (firebaseUser == null) {
          return LoginScreen(authService: authService);
        }

        return FutureBuilder<GymUserModel>(
          future: authService.loadUserProfile(firebaseUser),
          builder: (context, profileSnapshot) {
            if (profileSnapshot.connectionState == ConnectionState.waiting) {
              return const Scaffold(
                body: Center(child: CircularProgressIndicator()),
              );
            }

            if (profileSnapshot.hasError) {
              return Scaffold(
                body: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'No se pudo cargar el perfil: ${profileSnapshot.error}',
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 16),
                        OutlinedButton.icon(
                          onPressed: authService.signOut,
                          icon: const Icon(Icons.logout),
                          label: const Text('CERRAR SESIÓN'),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }

            final currentProfile = profileSnapshot.data!;
            if (currentProfile.isCoach) {
              return AdminHomeScreen(
                adminUser: currentProfile,
                authService: authService,
                gymDataService: gymDataService,
              );
            }

            return StudentHomeScreen(
              user: currentProfile,
              authService: authService,
              gymDataService: gymDataService,
              holidayService: holidayService,
              timerNotificationService: timerNotificationService,
              pushNotificationService: pushNotificationService,
            );
          },
        );
      },
    );
  }
}
