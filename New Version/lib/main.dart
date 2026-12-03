import 'package:flutter/material.dart';

import 'sky/sky_screen.dart';
import 'stacking/stacking_screen.dart';

void main() => runApp(const CelestifyFeaturesApp());

class CelestifyFeaturesApp extends StatelessWidget {
  const CelestifyFeaturesApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Celestify',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF9FAFFA),
          brightness: Brightness.dark,
        ),
        scaffoldBackgroundColor: const Color(0xFF10131D),
      ),
      routes: {
        '/': (_) => const CelestifyHome(),
        '/sky': (_) => const SkyScreen(),
        '/stacking': (_) => const StackingScreen(),
      },
    );
  }
}

class CelestifyHome extends StatelessWidget {
  const CelestifyHome({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Celestify')),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 660),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 28, 20, 24),
              children: [
                Text(
                  'Ready for tonight?',
                  style: theme.textTheme.headlineLarge,
                ),
                const SizedBox(height: 12),
                Text(
                  'Explore the sky from your location, or align and combine your astro photos.',
                  style: theme.textTheme.bodyLarge,
                ),
                const SizedBox(height: 26),
                _ToolButton(
                  label: 'Sky',
                  icon: Icons.auto_awesome_outlined,
                  summary: 'Open the live sky map.',
                  onTap: () => Navigator.of(context).pushNamed('/sky'),
                ),
                const SizedBox(height: 12),
                _ToolButton(
                  label: 'Stacking',
                  icon: Icons.layers_outlined,
                  summary:
                      'Align frames by their stars and save a stacked PNG.',
                  onTap: () => Navigator.of(context).pushNamed('/stacking'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ToolButton extends StatelessWidget {
  const _ToolButton({
    required this.label,
    required this.icon,
    required this.summary,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final String summary;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        leading: Icon(icon),
        title: Text(label),
        subtitle: Text(summary),
        trailing: const Icon(Icons.chevron_right),
        onTap: onTap,
      ),
    );
  }
}
