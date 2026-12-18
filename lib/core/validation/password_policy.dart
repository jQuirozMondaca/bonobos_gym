class PasswordPolicy {
  static const int minimumLength = 8;
  static const String instructions =
      'Mínimo 8 caracteres: letras y números, una mayúscula y un carácter especial.';

  static String? validate(String? value) {
    if (value == null || value.length < minimumLength) {
      return 'Mínimo 8 caracteres';
    }

    final strongPassword = RegExp(
      r'^(?=.*[A-Za-z])(?=.*\d)(?=.*[A-Z])(?=.*[^A-Za-z0-9\s]).{8,}$',
    );
    if (!strongPassword.hasMatch(value)) {
      return 'Usa letras, números, una mayúscula y un carácter especial';
    }
    return null;
  }
}
