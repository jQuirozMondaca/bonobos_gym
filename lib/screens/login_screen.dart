import 'package:material_ui/material_ui.dart';

import '../core/theme/app_theme.dart';
import '../models/user_model.dart';
import '../services/auth_service.dart';
import '../widgets/brand_widgets.dart';

/// Pantalla de autenticación para Bonobos Gym.
/// Permite iniciar sesión con correo/contraseña, crear una cuenta desde cero
/// o ingresar utilizando una cuenta de Google.
class LoginScreen extends StatefulWidget {
  final AuthService authService;

  /// Callback opcional que notifica a la pantalla padre cuando el login fue exitoso.
  final ValueChanged<GymUserModel>? onAuthenticated;

  const LoginScreen({
    super.key,
    required this.authService,
    this.onAuthenticated,
  });

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _phoneController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  // `false` = Iniciar sesión | `true` = Crear cuenta desde cero
  bool _isRegisterMode = false;
  bool _isSubmitting = false;
  bool _obscurePassword = true;
  bool _obscureConfirmation = true;
  String? _errorMessage;

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _phoneController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  /// Envía el formulario de inicio de sesión o creación de cuenta con correo.
  Future<void> _submitEmailForm() async {
    FocusScope.of(context).unfocus();
    setState(() => _errorMessage = null);

    if (!_formKey.currentState!.validate()) return;

    setState(() => _isSubmitting = true);

    try {
      final GymUserModel user;
      if (_isRegisterMode) {
        user = await widget.authService.signUpWithEmail(
          email: _emailController.text,
          phoneNumber: _phoneController.text,
          password: _passwordController.text,
          displayName: _nameController.text,
        );
      } else {
        user = await widget.authService.signInWithEmail(
          email: _emailController.text,
          password: _passwordController.text,
        );
      }

      if (!mounted) return;
      widget.onAuthenticated?.call(user);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  /// Inicia sesión o registra al usuario mediante su cuenta de Google.
  Future<void> _handleGoogleSignIn() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _errorMessage = null;
      _isSubmitting = true;
    });

    try {
      final user = await widget.authService.signInWithGoogle();
      if (!mounted) return;
      widget.onAuthenticated?.call(user);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  void _toggleMode(bool registerMode) {
    setState(() {
      _isRegisterMode = registerMode;
      _errorMessage = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Logo oficial circular de Bonobos Gym
                  const Center(child: BonobosLogoBadge(size: 190)),
                  const SizedBox(height: 18),

                  Text(
                    _isRegisterMode ? 'CREA TU CUENTA' : 'BIENVENIDO DE VUELTA',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _isRegisterMode
                        ? 'Regístrate para ver tus rutinas, registrar cargas y reservar bloques.'
                        : 'Ingresa con tu cuenta para entrenar y gestionar tus horarios.',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 22),

                  // Selector de pestañas: Iniciar sesión vs. Crear cuenta
                  Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: AppTheme.surfaceDark,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppTheme.borderDark),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: _ModeTabButton(
                            label: 'Iniciar sesión',
                            selected: !_isRegisterMode,
                            onTap: _isSubmitting
                                ? null
                                : () => _toggleMode(false),
                          ),
                        ),
                        Expanded(
                          child: _ModeTabButton(
                            label: 'Crear cuenta',
                            selected: _isRegisterMode,
                            onTap: _isSubmitting
                                ? null
                                : () => _toggleMode(true),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),

                  // Tarjeta del formulario
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Form(
                        key: _formKey,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (_isRegisterMode) ...[
                              TextFormField(
                                controller: _nameController,
                                textInputAction: TextInputAction.next,
                                enabled: !_isSubmitting,
                                decoration: const InputDecoration(
                                  labelText: 'Nombre completo',
                                  prefixIcon: Icon(
                                    Icons.person_outline,
                                    color: AppTheme.acidLime,
                                  ),
                                ),
                                validator: (value) {
                                  if (!_isRegisterMode) return null;
                                  if (value == null ||
                                      value.trim().length < 2) {
                                    return 'Ingresa tu nombre';
                                  }
                                  return null;
                                },
                              ),
                              const SizedBox(height: 14),
                            ],

                            TextFormField(
                              controller: _emailController,
                              keyboardType: TextInputType.emailAddress,
                              textInputAction: TextInputAction.next,
                              enabled: !_isSubmitting,
                              decoration: const InputDecoration(
                                labelText: 'Correo electrónico',
                                prefixIcon: Icon(
                                  Icons.email_outlined,
                                  color: AppTheme.acidLime,
                                ),
                              ),
                              validator: (value) {
                                final text = value?.trim() ?? '';
                                if (text.isEmpty || !text.contains('@')) {
                                  return 'Ingresa un correo válido';
                                }
                                return null;
                              },
                            ),
                            const SizedBox(height: 14),
                            if (_isRegisterMode) ...[
                              TextFormField(
                                controller: _phoneController,
                                keyboardType: TextInputType.phone,
                                textInputAction: TextInputAction.next,
                                enabled: !_isSubmitting,
                                decoration: const InputDecoration(
                                  labelText: 'Teléfono',
                                  prefixIcon: Icon(
                                    Icons.phone_outlined,
                                    color: AppTheme.acidLime,
                                  ),
                                ),
                                validator: (value) {
                                  if (!_isRegisterMode) return null;
                                  if (value == null || value.trim().isEmpty) {
                                    return 'Ingresa tu teléfono';
                                  }
                                  return null;
                                },
                              ),
                              const SizedBox(height: 14),
                            ],

                            TextFormField(
                              controller: _passwordController,
                              obscureText: _obscurePassword,
                              textInputAction: _isRegisterMode
                                  ? TextInputAction.next
                                  : TextInputAction.done,
                              enabled: !_isSubmitting,
                              onFieldSubmitted: (_) {
                                if (!_isRegisterMode) _submitEmailForm();
                              },
                              decoration: InputDecoration(
                                labelText: 'Contraseña',
                                prefixIcon: const Icon(
                                  Icons.lock_outline,
                                  color: AppTheme.acidLime,
                                ),
                                helperText: _isRegisterMode
                                    ? 'Mínimo 8 caracteres: letras y números, una mayúscula y un carácter especial.'
                                    : null,
                                helperMaxLines: 3,
                                errorMaxLines: 3,
                                suffixIcon: IconButton(
                                  icon: Icon(
                                    _obscurePassword
                                        ? Icons.visibility_off_outlined
                                        : Icons.visibility_outlined,
                                    color: AppTheme.textMuted,
                                  ),
                                  onPressed: () {
                                    setState(() {
                                      _obscurePassword = !_obscurePassword;
                                    });
                                  },
                                ),
                              ),
                              validator: (value) {
                                if (value == null) {
                                  return 'Ingresa tu contraseña';
                                }
                                if (_isRegisterMode) {
                                  if (value.length < 8) {
                                    return 'Mínimo 8 caracteres';
                                  }
                                  final strongPassword = RegExp(
                                    r'^(?=.*[A-Za-z])(?=.*\d)(?=.*[A-Z])(?=.*[^A-Za-z0-9\s]).{8,}$',
                                  );
                                  if (!strongPassword.hasMatch(value)) {
                                    return 'Usa letras, números, una mayúscula y un carácter especial';
                                  }
                                } else if (value.length < 6) {
                                  return 'Mínimo 6 caracteres';
                                }
                                return null;
                              },
                            ),
                            if (_isRegisterMode) ...[
                              const SizedBox(height: 14),
                              TextFormField(
                                controller: _confirmPasswordController,
                                obscureText: _obscureConfirmation,
                                textInputAction: TextInputAction.done,
                                enabled: !_isSubmitting,
                                onFieldSubmitted: (_) => _submitEmailForm(),
                                decoration: InputDecoration(
                                  labelText: 'Repite la contraseña',
                                  prefixIcon: const Icon(
                                    Icons.lock_outline,
                                    color: AppTheme.acidLime,
                                  ),
                                  errorMaxLines: 2,
                                  suffixIcon: IconButton(
                                    key: const ValueKey(
                                      'toggleConfirmationVisibility',
                                    ),
                                    icon: Icon(
                                      _obscureConfirmation
                                          ? Icons.visibility_off_outlined
                                          : Icons.visibility_outlined,
                                      color: AppTheme.textMuted,
                                    ),
                                    onPressed: () {
                                      setState(() {
                                        _obscureConfirmation =
                                            !_obscureConfirmation;
                                      });
                                    },
                                  ),
                                ),
                                validator: (value) {
                                  if (!_isRegisterMode) return null;
                                  if (value == null || value.isEmpty) {
                                    return 'Repite tu contraseña';
                                  }
                                  if (value != _passwordController.text) {
                                    return 'Las contraseñas no coinciden';
                                  }
                                  return null;
                                },
                              ),
                            ],

                            if (_errorMessage != null) ...[
                              const SizedBox(height: 14),
                              Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: AppTheme.dangerRed.withValues(
                                    alpha: 0.14,
                                  ),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: AppTheme.dangerRed),
                                ),
                                child: Text(
                                  _errorMessage!,
                                  style: const TextStyle(
                                    color: AppTheme.textWhite,
                                    fontSize: 12.5,
                                  ),
                                ),
                              ),
                            ],

                            const SizedBox(height: 18),

                            ElevatedButton(
                              onPressed: _isSubmitting
                                  ? null
                                  : _submitEmailForm,
                              child: _isSubmitting
                                  ? const SizedBox(
                                      height: 20,
                                      width: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2.2,
                                        color: AppTheme.backgroundBlack,
                                      ),
                                    )
                                  : Text(
                                      _isRegisterMode
                                          ? 'CREAR CUENTA'
                                          : 'ENTRAR AL GYM',
                                    ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),

                  const SizedBox(height: 18),

                  // Separador visual
                  Row(
                    children: [
                      const Expanded(
                        child: Divider(color: AppTheme.borderDark),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Text(
                          'O CONTINÚA CON',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                      const Expanded(
                        child: Divider(color: AppTheme.borderDark),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  // Botón de acceso con cuenta de Google
                  OutlinedButton.icon(
                    onPressed: _isSubmitting ? null : _handleGoogleSignIn,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppTheme.textWhite,
                      backgroundColor: AppTheme.surfaceDark,
                      side: const BorderSide(color: AppTheme.borderDark),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(
                      Icons.g_mobiledata,
                      size: 28,
                      color: AppTheme.acidLime,
                    ),
                    label: const Text(
                      'Continuar con cuenta de Google',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ModeTabButton extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback? onTap;

  const _ModeTabButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: selected ? AppTheme.acidLime : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
        ),
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: selected ? AppTheme.backgroundBlack : AppTheme.textMuted,
            fontWeight: FontWeight.w800,
            fontSize: 13.5,
          ),
        ),
      ),
    );
  }
}
