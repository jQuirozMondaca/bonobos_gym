import 'dart:async';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart'
    show debugPrint, defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:google_sign_in/google_sign_in.dart';

import '../core/validation/password_policy.dart';
import '../firebase_options.dart';
import '../models/user_model.dart';
import 'local_storage_service.dart';

class AuthService {
  final FirebaseAuth? _authOverride;
  final FirebaseFirestore? _firestoreOverride;
  final FirebaseStorage? _storageOverride;
  late final GoogleSignIn _googleSignIn = GoogleSignIn(
    clientId: defaultTargetPlatform == TargetPlatform.iOS
        ? DefaultFirebaseOptions.ios.iosClientId
        : null,
  );
  final LocalStorageService _localStorage;
  Completer<void>? _signUpCompletion;
  Future<GymUserModel>? _pendingProfileLoad;
  String? _pendingProfileUid;

  AuthService(
    this._localStorage, {
    FirebaseAuth? auth,
    FirebaseFirestore? firestore,
    FirebaseStorage? storage,
  }) : _authOverride = auth,
       _firestoreOverride = firestore,
       _storageOverride = storage;

  FirebaseAuth get _auth => _authOverride ?? FirebaseAuth.instance;
  FirebaseFirestore get _firestore =>
      _firestoreOverride ?? FirebaseFirestore.instance;
  FirebaseStorage get _storage => _storageOverride ?? FirebaseStorage.instance;

  Stream<User?> get authStateChanges => _auth.authStateChanges();

  User? get currentFirebaseUser => _auth.currentUser;

  Future<GymUserModel> loadUserProfile(User firebaseUser) async {
    final signUpCompletion = _signUpCompletion;
    if (signUpCompletion != null) await signUpCompletion.future;

    final providerId = firebaseUser.providerData
        .map((provider) => provider.providerId)
        .firstWhere(
          (providerId) => providerId != 'firebase',
          orElse: () => 'password',
        );
    final provider = providerId == 'google.com' ? 'google' : providerId;

    return _loadOrCreateProfile(firebaseUser: firebaseUser, provider: provider);
  }

  Future<GymUserModel> signUpWithEmail({
    required String email,
    required String phoneNumber,
    required String password,
    required String displayName,
  }) async {
    final passwordError = PasswordPolicy.validate(password);
    if (passwordError != null) throw ArgumentError(passwordError);

    final signUpCompletion = Completer<void>();
    _signUpCompletion = signUpCompletion;
    try {
      final credential = await _auth.createUserWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );

      final user = credential.user!;
      await user.updateDisplayName(displayName.trim());

      final profile = GymUserModel(
        uid: user.uid,
        email: email.trim(),
        displayName: displayName.trim(),
        phoneNumber: phoneNumber.trim(),
        role: UserRole.student,
        authProvider: 'password',
        createdAt: DateTime.now(),
      );

      await _saveUserProfileEverywhere(profile);
      return profile;
    } finally {
      if (identical(_signUpCompletion, signUpCompletion)) {
        _signUpCompletion = null;
      }
      if (!signUpCompletion.isCompleted) signUpCompletion.complete();
    }
  }

  Future<GymUserModel> signInWithEmail({
    required String email,
    required String password,
  }) async {
    final credential = await _auth.signInWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );

    return _loadOrCreateProfile(
      firebaseUser: credential.user!,
      provider: 'password',
    );
  }

  Future<GymUserModel> signInWithGoogle() async {
    late final UserCredential userCredential;
    if (kIsWeb) {
      final provider = GoogleAuthProvider()
        ..setCustomParameters({'prompt': 'select_account'});
      userCredential = await _auth.signInWithPopup(provider);
    } else {
      final googleUser = await _googleSignIn.signIn();
      if (googleUser == null) {
        throw Exception('Inicio de sesión con Google cancelado.');
      }

      final googleAuth = await googleUser.authentication;
      final credential = GoogleAuthProvider.credential(
        accessToken: googleAuth.accessToken,
        idToken: googleAuth.idToken,
      );
      userCredential = await _auth.signInWithCredential(credential);
    }

    return _loadOrCreateProfile(
      firebaseUser: userCredential.user!,
      provider: 'google',
    );
  }

  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final passwordError = PasswordPolicy.validate(newPassword);
    if (passwordError != null) throw ArgumentError(passwordError);

    final user = _auth.currentUser;
    if (user == null || user.email == null || user.email!.isEmpty) {
      throw FirebaseAuthException(
        code: 'user-not-found',
        message: 'No hay una sesión activa con correo válido.',
      );
    }

    final hasPasswordProvider = user.providerData.any(
      (info) => info.providerId == 'password',
    );
    if (!hasPasswordProvider) {
      throw FirebaseAuthException(
        code: 'provider-not-supported',
        message: 'Tu cuenta inició con Google y no tiene clave de correo configurada.',
      );
    }

    final credential = EmailAuthProvider.credential(
      email: user.email!,
      password: currentPassword,
    );

    await user.reauthenticateWithCredential(credential);
    await user.updatePassword(newPassword);
  }

  Future<GymUserModel> updateStudentProfile({
    required String email,
    required String phoneNumber,
    required DateTime? birthDate,
    String? currentPassword,
    String? newPassword,
  }) async {
    final user = _auth.currentUser;
    if (user == null || user.email == null || user.email!.isEmpty) {
      throw FirebaseAuthException(
        code: 'user-not-found',
        message: 'No hay una sesión activa con correo válido.',
      );
    }

    final normalizedEmail = email.trim();
    if (normalizedEmail.isEmpty || !normalizedEmail.contains('@')) {
      throw ArgumentError('Ingresa un correo válido.');
    }

    final emailChanged = normalizedEmail != user.email;
    final passwordChanged = newPassword != null && newPassword.isNotEmpty;
    if (passwordChanged) {
      final hasPasswordProvider = user.providerData.any(
        (info) => info.providerId == 'password',
      );
      if (!hasPasswordProvider) {
        throw FirebaseAuthException(
          code: 'provider-not-supported',
          message: 'La contraseña de esta cuenta se administra con Google.',
        );
      }
      final passwordError = PasswordPolicy.validate(newPassword);
      if (passwordError != null) throw ArgumentError(passwordError);
    }

    if (emailChanged || passwordChanged) {
      await _reauthenticateForProfileUpdate(user, currentPassword);
    }

    if (emailChanged) await user.verifyBeforeUpdateEmail(normalizedEmail);
    if (passwordChanged) await user.updatePassword(newPassword);

    final cleanPhoneNumber = phoneNumber.trim();
    final cachedUser = _localStorage.getCachedUser();
    final currentProfile = cachedUser?.uid == user.uid ? cachedUser : null;
    final updatedProfile =
        (currentProfile ??
                GymUserModel(
                  uid: user.uid,
                  email: user.email!,
                  displayName: user.displayName ?? 'Alumno Bonobos',
                  role: UserRole.student,
                  authProvider:
                      user.providerData.any(
                        (info) => info.providerId == 'google.com',
                      )
                      ? 'google'
                      : 'password',
                ))
            .copyWith(
              email: user.email!,
              phoneNumber: cleanPhoneNumber.isEmpty ? null : cleanPhoneNumber,
              clearPhoneNumber: cleanPhoneNumber.isEmpty,
              birthDate: birthDate,
              clearBirthDate: birthDate == null,
            );

    await _firestore.collection('users').doc(user.uid).set({
      'uid': user.uid,
      'email': user.email,
      'phoneNumber': cleanPhoneNumber.isEmpty ? null : cleanPhoneNumber,
      'birthDate': birthDate?.toIso8601String(),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    await _localStorage.saveCurrentUser(updatedProfile);
    return updatedProfile;
  }

  Future<void> _reauthenticateForProfileUpdate(
    User user,
    String? currentPassword,
  ) async {
    final hasPasswordProvider = user.providerData.any(
      (info) => info.providerId == 'password',
    );
    if (hasPasswordProvider) {
      if (currentPassword == null || currentPassword.isEmpty) {
        throw ArgumentError(
          'Ingresa tu clave actual para confirmar el cambio.',
        );
      }
      final credential = EmailAuthProvider.credential(
        email: user.email!,
        password: currentPassword,
      );
      await user.reauthenticateWithCredential(credential);
      return;
    }

    final hasGoogleProvider = user.providerData.any(
      (info) => info.providerId == 'google.com',
    );
    if (hasGoogleProvider) {
      if (kIsWeb) {
        await user.reauthenticateWithPopup(GoogleAuthProvider());
        return;
      }

      final googleUser = await _googleSignIn.signIn();
      if (googleUser == null) {
        throw FirebaseAuthException(
          code: 'user-cancelled',
          message: 'Se canceló la confirmación con Google.',
        );
      }
      if (googleUser.email.toLowerCase() != user.email?.toLowerCase()) {
        throw FirebaseAuthException(
          code: 'wrong-account',
          message: 'Confirma el cambio con la cuenta de Google del perfil.',
        );
      }
      final googleAuth = await googleUser.authentication;
      final credential = GoogleAuthProvider.credential(
        accessToken: googleAuth.accessToken,
        idToken: googleAuth.idToken,
      );
      await user.reauthenticateWithCredential(credential);
      return;
    }

    throw FirebaseAuthException(
      code: 'provider-not-supported',
      message: 'Este método de acceso no permite actualizar el perfil.',
    );
  }

  Future<String> updateProfilePhoto(
    Uint8List imageBytes, {
    String contentType = 'image/jpeg',
  }) async {
    final user = _auth.currentUser;
    if (user == null) {
      throw Exception('Usuario no autenticado.');
    }
    if (imageBytes.isEmpty || !contentType.startsWith('image/')) {
      throw ArgumentError('La imagen de perfil no es válida.');
    }

    final ref = _storage.ref().child('profile_photos').child('${user.uid}.jpg');
    final metadata = SettableMetadata(contentType: contentType);

    final uploadTask = ref.putData(imageBytes, metadata);
    final snapshot = await uploadTask;
    if (snapshot.state != TaskState.success) {
      throw Exception('No se pudo completar la subida de la imagen.');
    }

    final downloadUrl = await ref.getDownloadURL();

    await user.updatePhotoURL(downloadUrl);
    await _firestore.collection('users').doc(user.uid).set({
      'photoUrl': downloadUrl,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    final cachedUser = _localStorage.getCachedUser();
    final updatedLocal =
        (cachedUser ??
                GymUserModel(
                  uid: user.uid,
                  email: user.email ?? '',
                  displayName: user.displayName ?? 'Alumno Bonobos',
                  role: UserRole.student,
                  authProvider: 'google',
                ))
            .copyWith(photoUrl: downloadUrl);

    await _localStorage.saveCurrentUser(updatedLocal);
    return downloadUrl;
  }

  Future<void> signOut() async {
    if (!kIsWeb) await _googleSignIn.signOut();
    await _auth.signOut();
    await _localStorage.saveCurrentUser(null);
  }

  /// Evita que el login y el escuchador de sesión carguen o creen el mismo
  /// perfil en paralelo: la segunda escritura llegaría sobre un documento ya
  /// creado y las reglas de Firestore la rechazarían.
  Future<GymUserModel> _loadOrCreateProfile({
    required User firebaseUser,
    required String provider,
  }) {
    final pending = _pendingProfileLoad;
    if (pending != null && _pendingProfileUid == firebaseUser.uid) {
      return pending;
    }

    final load = _fetchOrCreateProfile(
      firebaseUser: firebaseUser,
      provider: provider,
    );
    _pendingProfileLoad = load;
    _pendingProfileUid = firebaseUser.uid;
    return load.whenComplete(() {
      if (identical(_pendingProfileLoad, load)) {
        _pendingProfileLoad = null;
        _pendingProfileUid = null;
      }
    });
  }

  Future<GymUserModel> _fetchOrCreateProfile({
    required User firebaseUser,
    required String provider,
  }) async {
    final docRef = _firestore.collection('users').doc(firebaseUser.uid);
    final snapshot = await docRef.get();

    GymUserModel profile;
    if (snapshot.exists && snapshot.data() != null) {
      profile = GymUserModel.fromMap(
        snapshot.data()!,
        fallbackUid: firebaseUser.uid,
      );
      final authEmail = firebaseUser.email?.trim();
      if (authEmail != null &&
          authEmail.isNotEmpty &&
          profile.email != authEmail) {
        profile = profile.copyWith(email: authEmail);
        await _syncProfileField(docRef, {
          'uid': firebaseUser.uid,
          'email': authEmail,
        });
      }
      final authDisplayName = firebaseUser.displayName?.trim();
      if (profile.displayName == 'Alumno Bonobos' &&
          authDisplayName != null &&
          authDisplayName.isNotEmpty) {
        profile = profile.copyWith(displayName: authDisplayName);
        await _syncProfileField(docRef, {
          'uid': firebaseUser.uid,
          'displayName': authDisplayName,
        });
      }
      if ((profile.photoUrl == null || profile.photoUrl!.isEmpty) &&
          firebaseUser.photoURL != null &&
          firebaseUser.photoURL!.isNotEmpty) {
        profile = profile.copyWith(photoUrl: firebaseUser.photoURL);
      }
    } else {
      profile = GymUserModel(
        uid: firebaseUser.uid,
        email: firebaseUser.email ?? '',
        displayName: firebaseUser.displayName ?? 'Alumno Bonobos',
        photoUrl: firebaseUser.photoURL,
        role: UserRole.student,
        authProvider: provider,
        createdAt: DateTime.now(),
      );
      try {
        await docRef.set(profile.toMap(), SetOptions(merge: true));
      } on FirebaseException catch (error) {
        // Si otra pestaña o dispositivo creó el perfil justo antes, la
        // escritura cuenta como actualización y las reglas la rechazan.
        // En ese caso se usa el perfil que ya quedó guardado.
        if (error.code != 'permission-denied') rethrow;
        final existing = await docRef.get();
        final data = existing.data();
        if (!existing.exists || data == null) rethrow;
        profile = GymUserModel.fromMap(data, fallbackUid: firebaseUser.uid);
      }
    }

    await _localStorage.saveCurrentUser(profile);
    return profile;
  }

  /// Sincroniza datos informativos (correo o nombre) con Firestore sin
  /// impedir el ingreso si la escritura falla.
  Future<void> _syncProfileField(
    DocumentReference<Map<String, dynamic>> docRef,
    Map<String, dynamic> data,
  ) async {
    try {
      await docRef.set(data, SetOptions(merge: true));
    } on FirebaseException catch (error) {
      debugPrint('No se pudo sincronizar el perfil: ${error.code}');
    }
  }

  Future<void> _saveUserProfileEverywhere(GymUserModel profile) async {
    await _localStorage.saveCurrentUser(profile);
    await _firestore
        .collection('users')
        .doc(profile.uid)
        .set(profile.toMap(), SetOptions(merge: true));
  }
}
