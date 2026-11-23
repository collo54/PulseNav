import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../core/app_exceptions.dart';

/// Authentication state exposed to the app.
sealed class AuthState {
  const AuthState();

  /// Local guest state: no uid yet. Reading features stay usable.
  const factory AuthState.guest() = GuestAuthState;

  /// Signed in (anonymous or linked) with a stable [uid].
  const factory AuthState.signedIn(String uid) = SignedInAuthState;

  String? get uid;
}

class GuestAuthState extends AuthState {
  const GuestAuthState();

  @override
  String? get uid => null;

  @override
  bool operator ==(Object other) => other is GuestAuthState;

  @override
  int get hashCode => 0;

  @override
  String toString() => 'AuthState.guest';
}

class SignedInAuthState extends AuthState {
  const SignedInAuthState(this._uid);
  final String _uid;

  @override
  String get uid => _uid;

  @override
  bool operator ==(Object other) => other is SignedInAuthState && other._uid == _uid;

  @override
  int get hashCode => _uid.hashCode;

  @override
  String toString() => 'AuthState.signedIn($_uid)';
}

/// Result of a successful link. The uid is the same as before linking.
class LinkResult {
  const LinkResult(this.uid);
  final String uid;
}

typedef ConnectivityStreamFactory = Stream<List<ConnectivityResult>> Function();
typedef ConnectivityCheck = Future<List<ConnectivityResult>> Function();

bool _isOnline(List<ConnectivityResult> results) =>
    results.any((r) => r != ConnectivityResult.none);

/// Anonymous-first auth. Never shows UI and never throws from [ensureSignedIn].
class FirebaseAuthService {
  FirebaseAuthService({
    FirebaseAuth? auth,
    Stream<List<ConnectivityResult>>? connectivityStream,
    ConnectivityCheck? connectivityCheck,
    this.retryDelay = const Duration(seconds: 5),
    this.reconnectDelay = Duration.zero,
    this.maxOnlineRetries = 3,
  })  : _auth = auth ?? FirebaseAuth.instance,
        _connectivityStream =
            connectivityStream ?? Connectivity().onConnectivityChanged,
        _connectivityCheck =
            connectivityCheck ?? (() => Connectivity().checkConnectivity());

  final FirebaseAuth _auth;
  final Stream<List<ConnectivityResult>> _connectivityStream;
  final ConnectivityCheck _connectivityCheck;

  /// Gap between online retries. Must be at least 5 s in production.
  final Duration retryDelay;

  /// Delay before the retry after connectivity returns. Must be at most 10 s.
  final Duration reconnectDelay;

  final int maxOnlineRetries;

  final StreamController<AuthState> _controller = StreamController<AuthState>.broadcast();
  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;
  Timer? _timer;
  int _onlineRetries = 0;
  bool _attempting = false;
  bool _disposed = false;
  AuthState _state = const AuthState.guest();

  AuthState get current => _state;

  /// Emits the current state first, then every change.
  Stream<AuthState> get states async* {
    yield _state;
    yield* _controller.stream;
  }

  void _emit(AuthState s) {
    if (_disposed) return;
    if (s == _state) return;
    _state = s;
    _controller.add(s);
  }

  /// Signs in anonymously when there is no user. Returns guest on any failure.
  Future<AuthState> ensureSignedIn() async {
    try {
      final user = _auth.currentUser;
      if (user != null) {
        _emit(AuthState.signedIn(user.uid));
        return _state;
      }
      _listenForConnectivity();
      final online = await _safeOnline();
      if (!online) {
        _emit(const AuthState.guest());
        return _state;
      }
      await _attemptSignIn();
    } catch (_) {
      _emit(const AuthState.guest());
    }
    return _state;
  }

  Future<bool> _safeOnline() async {
    try {
      return _isOnline(await _connectivityCheck());
    } catch (_) {
      return false;
    }
  }

  void _listenForConnectivity() {
    if (_connectivitySub != null) return;
    _connectivitySub = _connectivityStream.listen((results) {
      if (_state.uid != null || !_isOnline(results)) return;
      // Connectivity restored while a guest: retry soon, fresh retry budget.
      _onlineRetries = 0;
      _schedule(reconnectDelay);
    }, onError: (_) {});
  }

  void _schedule(Duration delay) {
    _timer?.cancel();
    _timer = Timer(delay, () {
      unawaited(_attemptSignIn());
    });
  }

  Future<void> _attemptSignIn() async {
    if (_disposed || _attempting || _state.uid != null) return;
    _attempting = true;
    try {
      final existing = _auth.currentUser;
      final user = existing ?? (await _auth.signInAnonymously()).user;
      if (user != null) {
        _timer?.cancel();
        _onlineRetries = 0;
        _emit(AuthState.signedIn(user.uid));
        return;
      }
      _onAttemptFailed();
    } catch (_) {
      _onAttemptFailed();
    } finally {
      _attempting = false;
    }
  }

  void _onAttemptFailed() {
    _emit(const AuthState.guest());
    if (_onlineRetries < maxOnlineRetries) {
      _onlineRetries++;
      _schedule(retryDelay);
    }
    // After the retries are used up, wait for the next reconnect event.
  }

  /// Links an email/password credential to the current user.
  Future<LinkResult> linkEmail(String email, String password) =>
      linkCredential(EmailAuthProvider.credential(email: email, password: password));

  /// Links an already-obtained Google credential (or tokens).
  Future<LinkResult> linkGoogle({
    AuthCredential? credential,
    String? idToken,
    String? accessToken,
  }) {
    final cred = credential ??
        GoogleAuthProvider.credential(idToken: idToken, accessToken: accessToken);
    return linkCredential(cred);
  }

  /// Links [credential] via `linkWithCredential`. On failure the current
  /// anonymous user and uid stay untouched and [LinkFailedException] is thrown.
  Future<LinkResult> linkCredential(AuthCredential credential) async {
    final user = _auth.currentUser;
    if (user == null) {
      throw const LinkFailedException('Account linking failed: not signed in');
    }
    try {
      final result = await user.linkWithCredential(credential);
      final uid = result.user?.uid ?? user.uid;
      _emit(AuthState.signedIn(uid));
      return LinkResult(uid);
    } catch (_) {
      throw const LinkFailedException('Account linking failed');
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    _timer?.cancel();
    await _connectivitySub?.cancel();
    await _controller.close();
  }
}
