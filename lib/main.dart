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
import 'services/gym_data_service.dart';
import 'services/local_storage_service.dart';

/// Punto de entrada principal de la aplicación móvil Bonobos Gym (iOS y Android).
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

  runApp(
    BonobosGymApp(
      firebaseReady: firebaseReady,
      localStorage: localStorage,
      authService: authService,
      gymDataService: gymDataService,
    ),
  );
}

class BonobosGymApp extends StatefulWidget {
  final bool firebaseReady;
  final LocalStorageService localStorage;
  final AuthService authService;
  final GymDataService gymDataService;

  const BonobosGymApp({
    super.key,
    required this.firebaseReady,
    required this.localStorage,
    required this.authService,
    required this.gymDataService,
  });

  @override
  State<BonobosGymApp> createState() => _BonobosGymAppState();
}

class _BonobosGymAppState extends State<BonobosGymApp> {
  GymUserModel? _activeUser;

  @override
  void initState() {
    super.initState();
    // Carga usuario guardado en caché local para respuesta rápida inicial
    _activeUser = widget.localStorage.getCachedUser();
  }

  void _handleAuthenticated(GymUserModel user) {
    setState(() => _activeUser = user);
  }

  void _handleLogout() {
    setState(() => _activeUser = null);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Bonobos Gym',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.darkTheme,
      home: _buildRootScreen(),
    );
  }

  Widget _buildRootScreen() {
    if (!widget.firebaseReady) {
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
      stream: widget.authService.authStateChanges,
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

        // El perfil local solo complementa una sesión Firebase del mismo usuario.
        if (firebaseUser == null) {
          return LoginScreen(
            authService: widget.authService,
            onAuthenticated: _handleAuthenticated,
          );
        }

        final cachedProfile = _activeUser?.uid == firebaseUser.uid
            ? _activeUser
            : null;
        final currentProfile =
            cachedProfile ??
            GymUserModel(
              uid: firebaseUser.uid,
              email: firebaseUser.email ?? '',
              displayName: firebaseUser.displayName ?? 'Alumno Bonobos',
              role: UserRole.student,
            );

        if (currentProfile.isAdmin) {
          return AdminHomeScreen(
            adminUser: currentProfile,
            authService: widget.authService,
            gymDataService: widget.gymDataService,
            onLogout: _handleLogout,
          );
        }

        return StudentHomeScreen(
          user: currentProfile,
          authService: widget.authService,
          gymDataService: widget.gymDataService,
          onLogout: _handleLogout,
        );
      },
    );
  }
}
