import 'dart:async';

import 'package:flutter/material.dart';

import 'app_state.dart';
import 'native.dart';
import 'native_player.dart';
import 'theme.dart';
import 'screens/home_screen.dart';
import 'widgets/tv_focus.dart';

final app = AppState();

void main() {
  runZonedGuarded(() {
    WidgetsFlutterBinding.ensureInitialized();
    // Show readable errors instead of a blank/grey screen in release builds.
    ErrorWidget.builder = (details) => Material(
          color: Colors.black,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Text('${details.exception}\n\n${details.stack}',
                style: const TextStyle(color: Colors.redAccent, fontSize: 12)),
          ),
        );
    NativePlayer.init();
    // Draw the first frame immediately; settings load behind a spinner.
    runApp(const RezkaApp());
  }, (error, stack) => debugPrint('Uncaught: $error\n$stack'));
}

class RezkaApp extends StatelessWidget {
  const RezkaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Rezka',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      builder: (context, child) => DpadShortcuts(child: _AboveNavigationBar(child: child!)),
      home: const _Startup(),
    );
  }
}

/// Android draws apps edge-to-edge, behind the system navigation bar. Keep every
/// screen (and its dialogs, sheets, snackbars) above it; the bar's area is filled
/// with the background colour. The keyboard is handled by Scaffold as before:
/// while it is open `padding.bottom` is 0.
class _AboveNavigationBar extends StatelessWidget {
  final Widget child;
  const _AboveNavigationBar({required this.child});

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final bottom = mq.padding.bottom;
    return ColoredBox(
      color: Palette.bg,
      child: Padding(
        padding: EdgeInsets.only(bottom: bottom),
        child: MediaQuery(
          data: mq.removePadding(removeBottom: true).removeViewPadding(removeBottom: true),
          child: child,
        ),
      ),
    );
  }
}

class _Startup extends StatefulWidget {
  const _Startup();

  @override
  State<_Startup> createState() => _StartupState();
}

class _StartupState extends State<_Startup> {
  late Future<void> _init = _start();

  Future<void> _start() =>
      Future.wait([app.init(), Native.detectTv()]).timeout(const Duration(seconds: 15));

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<void>(
      future: _init,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }
        if (snap.hasError) {
          return Scaffold(
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.error_outline, size: 48),
                  const SizedBox(height: 12),
                  Text('Startup failed:\n${snap.error}', textAlign: TextAlign.center),
                  const SizedBox(height: 12),
                  FilledButton(
                    autofocus: true,
                    onPressed: () => setState(() => _init = _start()),
                    child: const Text('Retry'),
                  ),
                ]),
              ),
            ),
          );
        }
        return const HomeScreen();
      },
    );
  }
}
