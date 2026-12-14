// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'features/releases/ui/new_releases_screen.dart';

void main() {
  runApp(const ProviderScope(child: OttPulseApp()));
}

class OttPulseApp extends StatelessWidget {
  const OttPulseApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'OTT Pulse India',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.dark,
      darkTheme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorSchemeSeed: const Color(0xFF3186FF),
      ),
      home: const NewReleasesScreen(),
    );
  }
}
