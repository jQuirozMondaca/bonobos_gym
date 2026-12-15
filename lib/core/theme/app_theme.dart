import 'package:material_ui/material_ui.dart';

/// Clase que centraliza la identidad visual y paleta de colores de Bonobos Gym.
/// Se utiliza un diseño oscuro (dark mode) con acento verde limón ácido y alto contraste.
class AppTheme {
  // Color de fondo principal: negro profundo para reducir fatiga visual en el gym
  // y hacer resaltar los elementos clave.
  static const Color backgroundBlack = Color(0xFF0A0A0A);

  // Superficie para tarjetas, contenedores y barras inferiores: negro carbón
  // para generar profundidad sin perder el estilo oscuro.
  static const Color surfaceDark = Color(0xFF141414);

  // Bordes sutiles para separar tarjetas y campos sin saturar la vista.
  static const Color borderDark = Color(0xFF262626);

  // Color primario de marca: verde limón ácido extraído del logo y afiches.
  // Se reserva para acciones principales, estados activos y métricas destacadas.
  static const Color acidLime = Color(0xFFA3FF12);

  // Verde limón más suave para textos secundarios o fondos de badges sutiles.
  static const Color acidLimeSoft = Color(0xFF7ACC00);

  // Texto principal en blanco puro para máxima legibilidad bajo luces de gimnasio.
  static const Color textWhite = Color(0xFFFFFFFF);

  // Texto secundario en gris claro para etiquetas, fechas y descripciones.
  static const Color textMuted = Color(0xFFB3B3B3);

  // Colores semánticos para alertas, cupos llenos o bloqueos de cancelación.
  static const Color dangerRed = Color(0xFFFF453A);
  static const Color warningAmber = Color(0xFFFFD60A);

  /// Construye el ThemeData global de la aplicación para iOS y Android.
  static ThemeData get darkTheme {
    return ThemeData(
      // Activamos Material 3 para contar con componentes modernos y adaptables.
      useMaterial3: true,

      // Indicamos explícitamente que el tema base es oscuro.
      brightness: Brightness.dark,

      // Color de fondo general de los Scaffold.
      scaffoldBackgroundColor: backgroundBlack,

      // Esquema de colores oficial usado por widgets de Flutter.
      colorScheme: const ColorScheme.dark(
        primary: acidLime,
        onPrimary: backgroundBlack, // Texto negro sobre verde limón garantiza contraste.
        secondary: acidLimeSoft,
        onSecondary: backgroundBlack,
        surface: surfaceDark,
        onSurface: textWhite,
        error: dangerRed,
        onError: textWhite,
      ),

      // Estilo por defecto para las barras superiores (AppBar).
      appBarTheme: const AppBarTheme(
        backgroundColor: backgroundBlack,
        foregroundColor: textWhite,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: textWhite,
          fontSize: 18,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.6,
        ),
      ),

      // Estilo por defecto para las tarjetas (Card).
      cardTheme: CardThemeData(
        color: surfaceDark,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: borderDark, width: 1),
        ),
      ),

      // Estilo por defecto para botones elevados (CTA principales).
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: acidLime,
          foregroundColor: backgroundBlack,
          disabledBackgroundColor: borderDark,
          disabledForegroundColor: textMuted,
          textStyle: const TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: 15,
            letterSpacing: 0.4,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        ),
      ),

      // Estilo por defecto para campos de texto (kilos, repeticiones, login, etc.).
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: backgroundBlack,
        hintStyle: const TextStyle(color: textMuted, fontSize: 14),
        labelStyle: const TextStyle(color: textMuted, fontSize: 14),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 12,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: borderDark),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: acidLime, width: 1.5),
        ),
      ),

      // Jerarquía tipográfica base de la app.
      textTheme: const TextTheme(
        headlineMedium: TextStyle(
          color: textWhite,
          fontSize: 24,
          fontWeight: FontWeight.w900,
          letterSpacing: -0.3,
        ),
        titleMedium: TextStyle(
          color: textWhite,
          fontSize: 16,
          fontWeight: FontWeight.w700,
        ),
        bodyMedium: TextStyle(
          color: textWhite,
          fontSize: 14,
          fontWeight: FontWeight.w400,
        ),
        bodySmall: TextStyle(
          color: textMuted,
          fontSize: 12,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}
