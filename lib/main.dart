import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import 'core/theme/app_theme.dart';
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

  // 2. Inicializa Firebase Core.
  // Nota: Asegúrate de tener configurado GoogleService-Info.plist (iOS) y
  // google-services.json (Android) o FirebaseOptions generados con FlutterFire CLI.
  bool firebaseReady = true;
  try {
    await Firebase.initializeApp();
  } catch (_) {
    firebaseReady = false;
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
              'Configura Firebase en el proyecto (google-services.json / GoogleService-Info.plist) para activar la autenticación y sincronización.',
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

        // Si no hay sesión activa en Firebase Auth y no hay usuario local, mostramos Login
        if (firebaseUser == null && _activeUser == null) {
          return LoginScreen(
            authService: widget.authService,
            onAuthenticated: _handleAuthenticated,
          );
        }

        // Determinamos el perfil activo combinando caché local y datos básicos de FirebaseAuth
        final currentProfile =
            _activeUser ??
            GymUserModel(
              uid: firebaseUser!.uid,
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
