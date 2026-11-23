import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/app_exceptions.dart';
import '../services/firebase_auth_service.dart';

export '../services/firebase_auth_service.dart'
    show AuthState, GuestAuthState, SignedInAuthState, LinkResult;

final firebaseAuthServiceProvider = Provider<FirebaseAuthService>((ref) {
  final service = FirebaseAuthService();
  ref.onDispose(service.dispose);
  return service;
});

/// Current auth state: guest or signedIn(uid).
final authProvider = StreamProvider<AuthState>((ref) {
  return ref.watch(firebaseAuthServiceProvider).states;
});

/// Holds the last account-linking failure message, or null.
class LinkFailureNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  void clear() => state = null;

  Future<bool> linkEmail(String email, String password) =>
      _run(() => ref.read(firebaseAuthServiceProvider).linkEmail(email, password));

  Future<bool> linkGoogle({
    AuthCredential? credential,
    String? idToken,
    String? accessToken,
  }) =>
      _run(() => ref.read(firebaseAuthServiceProvider).linkGoogle(
            credential: credential,
            idToken: idToken,
            accessToken: accessToken,
          ));

  Future<bool> _run(Future<LinkResult> Function() action) async {
    state = null;
    try {
      await action();
      return true;
    } on LinkFailedException catch (e) {
      state = e.message;
      return false;
    }
  }
}

final linkFailureProvider =
    NotifierProvider<LinkFailureNotifier, String?>(LinkFailureNotifier.new);
