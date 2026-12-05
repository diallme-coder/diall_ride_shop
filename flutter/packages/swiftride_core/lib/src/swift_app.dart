import 'dart:async';

import 'package:flutter/material.dart';

import 'api_client.dart';
import 'realtime.dart';
import 'session.dart';
import 'theme.dart';
import 'widgets/common.dart';

/// Shared services for the widget tree. Read with `SwiftScope.of(context)`.
class SwiftScope extends InheritedWidget {
  const SwiftScope({super.key, required this.api, required this.session, required this.realtime, required this.theme, required super.child});

  final ApiClient api;
  final Session session;
  final RealtimeClient realtime;
  final ThemeController theme;

  /// The services never change for the life of the app, so no dependency is registered;
  /// this makes it safe to call from initState.
  static SwiftScope of(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<SwiftScope>();
    assert(scope != null, 'SwiftScope missing above this widget');
    return scope!;
  }

  @override
  bool updateShouldNotify(SwiftScope oldWidget) => false;
}

/// App root shared by every SwiftRide app: theme, session restore, sign-in gate and real-time connection.
class SwiftApp extends StatefulWidget {
  const SwiftApp({
    super.key,
    required this.title,
    required this.signedOut,
    required this.home,
    required this.allow,
    this.deniedMessage = 'This account cannot use this app.',
  });

  final String title;
  final WidgetBuilder signedOut;
  final WidgetBuilder home;

  /// Whether the signed-in account may use this app (checked against permissions).
  final bool Function(Session session) allow;
  final String deniedMessage;

  @override
  State<SwiftApp> createState() => _SwiftAppState();
}

class _SwiftAppState extends State<SwiftApp> {
  final api = ApiClient();
  late final session = Session(api);
  final realtime = RealtimeClient();
  final theme = ThemeController();
  String? _connectedUser;

  @override
  void initState() {
    super.initState();
    theme.load();
    session.addListener(_syncRealtime);
    session.restore();
  }

  void _syncRealtime() {
    final userId = session.user?.id;
    if (userId == _connectedUser) return;
    _connectedUser = userId;
    if (userId == null) {
      realtime.disconnect();
    } else {
      unawaited(realtime.connect(() async {
        try {
          await session.refreshMe(); // refreshes the access token when it has expired
        } catch (_) {}
        return api.accessToken;
      }));
    }
  }

  @override
  void dispose() {
    session.removeListener(_syncRealtime);
    realtime.disconnect();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SwiftScope(
      api: api,
      session: session,
      realtime: realtime,
      theme: theme,
      child: ValueListenableBuilder<ThemeMode>(
        valueListenable: theme,
        builder: (context, mode, _) => MaterialApp(
          title: widget.title,
          debugShowCheckedModeBanner: false,
          theme: SwiftTheme.light,
          darkTheme: SwiftTheme.dark,
          themeMode: mode,
          home: ListenableBuilder(
            listenable: session,
            builder: (context, _) {
              if (session.restoring) return const Scaffold(body: LoadingView(message: 'Starting SwiftRide…'));
              if (!session.isSignedIn) return widget.signedOut(context);
              if (!widget.allow(session)) {
                return Scaffold(
                  body: EmptyState(
                    icon: Icons.lock_outline,
                    title: 'No access',
                    message: widget.deniedMessage,
                    action: FilledButton(onPressed: session.signOut, child: const Text('Sign out')),
                  ),
                );
              }
              return KeyedSubtree(key: ValueKey(session.user!.id), child: widget.home(context));
            },
          ),
        ),
      ),
    );
  }
}
