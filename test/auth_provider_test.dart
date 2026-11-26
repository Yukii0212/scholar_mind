import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:scholar_mind/core/router/app_router.dart';
import 'package:scholar_mind/features/auth/providers/auth_provider.dart';

class _FakeUser extends Fake implements User {
  _FakeUser(this._uid, {this.displayName});

  final String _uid;

  @override
  String get uid => _uid;

  @override
  final String? displayName;
}

class _FakeAuth extends Fake implements FirebaseAuth {
  _FakeAuth(this.profiles);

  final Stream<User?> profiles;

  @override
  Stream<User?> userChanges() => profiles;
}

class _FakeContext extends Fake implements BuildContext {}

class _FakeAuthController extends AuthController {
  @override
  FutureOr<void> build() {}

  void setTransitioning(bool transitioning) {
    state = transitioning
        ? const AsyncValue.loading()
        : const AsyncValue.data(null);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('active user is hidden during account transitions', () async {
    final user = _FakeUser('account-a');
    final container = ProviderContainer(
      overrides: [
        authStateProvider.overrideWith((ref) => Stream.value(user)),
        authControllerProvider.overrideWith(_FakeAuthController.new),
      ],
    );
    addTearDown(container.dispose);

    await container.read(authStateProvider.future);

    expect(container.read(activeUserProvider)?.uid, 'account-a');

    final controller =
        container.read(authControllerProvider.notifier) as _FakeAuthController;

    controller.setTransitioning(true);

    expect(container.read(activeUserProvider), isNull);

    controller.setTransitioning(false);

    expect(container.read(activeUserProvider)?.uid, 'account-a');
  });

  test('router leaves login as soon as the signed-in session settles',
      () async {
    final users = StreamController<User?>();
    addTearDown(users.close);
    final container = ProviderContainer(
      overrides: [
        authStateProvider.overrideWith((ref) => users.stream),
        authControllerProvider.overrideWith(_FakeAuthController.new),
      ],
    );
    addTearDown(container.dispose);
    final router = container.listen(appRouterProvider, (_, __) {}).read();
    final controller =
        container.read(authControllerProvider.notifier) as _FakeAuthController;
    final location = Uri.parse('/import/share/shared-id');
    final guestMatches = router.configuration.findMatch(location.path);
    users.add(null);
    await pumpEventQueue();
    final guestRedirect = await router.configuration.topRedirect(
      _FakeContext(),
      guestMatches.last.buildState(router.configuration, guestMatches),
    );
    final loginMatches = router.configuration.findMatch(guestRedirect!);
    expect(loginMatches.uri.path, '/login');

    controller.setTransitioning(true);
    users.add(_FakeUser('account-a'));
    await pumpEventQueue();
    expect(
      await router.configuration.topRedirect(
        _FakeContext(),
        loginMatches.last.buildState(router.configuration, loginMatches),
      ),
      isNull,
    );

    controller.setTransitioning(false);
    await container.pump();
    expect(
      await router.configuration.topRedirect(
        _FakeContext(),
        loginMatches.last.buildState(router.configuration, loginMatches),
      ),
      location.path,
    );
  });

  test('profile changes update UI without replacing the backend session',
      () async {
    final profiles = StreamController<User?>();
    addTearDown(profiles.close);
    final user = _FakeUser('account-a', displayName: 'Yuki');
    final container = ProviderContainer(
      overrides: [
        firebaseAuthProvider.overrideWithValue(_FakeAuth(profiles.stream)),
        authStateProvider.overrideWith((ref) => Stream.value(user)),
        authControllerProvider.overrideWith(_FakeAuthController.new),
      ],
    );
    addTearDown(container.dispose);
    final profile = container.listen(activeProfileProvider, (_, __) {});
    await container.read(authStateProvider.future);
    expect(profile.read()?.displayName, 'Yuki');

    profiles.add(_FakeUser('account-a', displayName: 'Yuki Lai'));
    await pumpEventQueue();
    expect(profile.read()?.displayName, 'Yuki Lai');
    expect(container.read(activeUserProvider), same(user));
  });
}
