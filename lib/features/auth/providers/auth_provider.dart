import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../notes/providers/google_classroom_provider.dart';
import '../../notes/services/file_cache_service.dart';

part 'auth_provider.g.dart';

/// Primes the Google Sign-In platform channel on app start. Without this,
/// the very first `signIn()` call after a cold start (or after a full
/// `disconnect()`) can silently return before the native picker result is
/// delivered, which is why the button sometimes needs to be tapped twice.
/// Watch this once near the app root to trigger it.
@Riverpod(keepAlive: true)
class AuthWarmup extends _$AuthWarmup {
  @override
  void build() {
    unawaited(
      ref.read(googleSignInProvider).signInSilently().catchError((_) => null),
    );
  }
}

@Riverpod(keepAlive: true)
FirebaseAuth firebaseAuth(FirebaseAuthRef ref) => FirebaseAuth.instance;

@Riverpod(keepAlive: true)
GoogleSignIn googleSignIn(
  GoogleSignInRef ref,
) {
  return GoogleSignIn(
    scopes: const [
      'https://www.googleapis.com/auth/classroom.courses.readonly',
      'https://www.googleapis.com/auth/classroom.courseworkmaterials.readonly',
      'https://www.googleapis.com/auth/drive.readonly',
    ],
  );
}

@riverpod
Stream<User?> authState(AuthStateRef ref) {
  return ref.watch(firebaseAuthProvider).authStateChanges();
}

/// The user whose backend resources may currently be accessed.
///
/// Firebase can still report the previous user while a sign-out is in
/// progress, and it reports a newly signed-in user before the surrounding UI
/// has finished the sign-in operation. Gating user-scoped providers on the
/// controller prevents old listeners from crossing account boundaries.
final authSessionProvider = Provider<AsyncValue<User?>>((ref) {
  final authState = ref.watch(authStateProvider);
  final action = ref.watch(authControllerProvider);
  return action.isLoading ? const AsyncValue.loading() : authState;
});

final activeUserProvider = Provider<User?>((ref) {
  return ref.watch(authSessionProvider).asData?.value;
});

final _userChangesProvider = StreamProvider.autoDispose<User?>((ref) {
  return ref.watch(firebaseAuthProvider).userChanges();
});

final activeProfileProvider = Provider.autoDispose<User?>((ref) {
  final user = ref.watch(activeUserProvider);
  if (user == null) return null;
  final profile = ref.watch(_userChangesProvider).asData?.value;
  return profile?.uid == user.uid ? profile : user;
});

@Riverpod(keepAlive: true)
class AuthController extends _$AuthController {
  @override
  FutureOr<void> build() {}

  Future<void> signInWithGoogle() async {
    state = const AsyncValue.loading();

    try {
      final googleUser = await ref.read(googleSignInProvider).signIn();

      if (googleUser == null) {
        state = const AsyncValue.data(null);
        return;
      }

      final googleAuth = await googleUser.authentication;
      final credential = GoogleAuthProvider.credential(
        accessToken: googleAuth.accessToken,
        idToken: googleAuth.idToken,
      );

      await ref.read(firebaseAuthProvider).signInWithCredential(credential);
      state = const AsyncValue.data(null);
    } catch (error, stackTrace) {
      state = AsyncValue.error(error, stackTrace);
    }
  }

  Future<void> signOut() async {
    state = const AsyncValue.loading();

    ref.invalidate(classroomCoursesProvider);
    ref.invalidate(googleClassroomServiceProvider);

    try {
      final firebaseAuth = ref.read(firebaseAuthProvider);
      final googleSignIn = ref.read(googleSignInProvider);
      final userId = firebaseAuth.currentUser?.uid;

      try {
        await FirebaseFirestore.instance
            .waitForPendingWrites()
            .timeout(const Duration(seconds: 5));
      } catch (_) {}

      await firebaseAuth.signOut();

      Object? cleanupError;
      StackTrace? cleanupStackTrace;

      if (userId != null) {
        try {
          await FileCacheService.clearUserCache(userId);
        } catch (error, stackTrace) {
          cleanupError = error;
          cleanupStackTrace = stackTrace;
        }
      }

      try {
        await googleSignIn.disconnect();
      } catch (_) {
        try {
          await googleSignIn.signOut();
        } catch (error, stackTrace) {
          cleanupError ??= error;
          cleanupStackTrace ??= stackTrace;
        }
      }

      if (cleanupError != null) {
        Error.throwWithStackTrace(cleanupError, cleanupStackTrace!);
      }

      state = const AsyncValue.data(null);
    } catch (error, stackTrace) {
      state = AsyncValue.error(error, stackTrace);
    }
  }
}
