import 'package:flutter/material.dart';

import 'app_state.dart';
import 'screens/home_screen.dart';

final app = AppState();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await app.init();
  runApp(const RezkaApp());
}

class RezkaApp extends StatelessWidget {
  const RezkaApp({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF3D8BFD),
      brightness: Brightness.dark,
    );
    return MaterialApp(
      title: 'Rezka',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorScheme: scheme, useMaterial3: true),
      home: const HomeScreen(),
    );
  }
}
