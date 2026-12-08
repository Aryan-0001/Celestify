import 'package:flutter/material.dart';

import 'sky/sky_screen.dart';
import 'stacking/stacking_screen.dart';
import 'ui/celestify_theme.dart';

void main() => runApp(const CelestifyFeaturesApp());

class CelestifyFeaturesApp extends StatelessWidget {
  const CelestifyFeaturesApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Celestify',
      debugShowCheckedModeBanner: false,
      theme: celestifyTheme(),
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
            child: LayoutBuilder(
              builder: (context, constraints) {
                final wide = constraints.maxWidth >= 590;
                final tools = Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'YOUR TOOLS',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        letterSpacing: 1.7,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    _ToolButton(
                      label: 'Sky',
                      icon: Icons.explore_outlined,
                      accent: theme.colorScheme.primary,
                      summary: 'Open the live sky map.',
                      onTap: () => Navigator.of(context).pushNamed('/sky'),
                    ),
                    const SizedBox(height: 12),
                    _ToolButton(
                      label: 'Stacking',
                      icon: Icons.layers_outlined,
                      accent: theme.colorScheme.secondary,
                      summary:
                          'Align frames by their stars and save a stacked PNG.',
                      onTap: () => Navigator.of(context).pushNamed('/stacking'),
                    ),
                  ],
                );
                return ListView(
                  padding: EdgeInsets.fromLTRB(20, wide ? 16 : 26, 20, 24),
                  children: [
                    if (wide)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Expanded(child: _HomeHero()),
                          const SizedBox(width: 14),
                          Expanded(child: tools),
                        ],
                      )
                    else ...[
                      const _HomeHero(),
                      const SizedBox(height: 24),
                      tools,
                    ],
                  ],
                );
              },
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
    required this.accent,
    required this.summary,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final Color accent;
  final String summary;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        leading: DecoratedBox(
          decoration: BoxDecoration(
            color: accent.withAlpha(24),
            borderRadius: BorderRadius.circular(12),
          ),
          child: SizedBox(
            width: 44,
            height: 44,
            child: Icon(icon, color: accent),
          ),
        ),
        title: Text(label, style: Theme.of(context).textTheme.titleMedium),
        subtitle: Text(summary),
        trailing: Icon(Icons.arrow_outward_rounded, size: 19, color: accent),
        onTap: onTap,
      ),
    );
  }
}

class _HomeHero extends StatelessWidget {
  const _HomeHero();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.bottomLeft,
            end: Alignment.topRight,
            colors: [Color(0xff142035), Color(0xff193344)],
          ),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: colors.outlineVariant),
        ),
        child: Stack(
          children: [
            const Positioned.fill(
              child: IgnorePointer(
                child: ExcludeSemantics(
                  child: CustomPaint(painter: _OrbitArt()),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 22, 22, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'ASTRONOMY COMPANION',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colors.primary,
                      letterSpacing: 1.8,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Ready for tonight?',
                    style: theme.textTheme.headlineLarge,
                  ),
                  const SizedBox(height: 8),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 345),
                    child: Text(
                      'Explore the sky from your location, or align and combine your astro photos.',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                        height: 1.45,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OrbitArt extends CustomPainter {
  const _OrbitArt();

  @override
  void paint(Canvas canvas, Size size) {
    // Decorative line art only. It is deliberately dim behind the text and
    // never presented as actual stars or an observing map.
    final origin = Offset(size.width * .87, size.height * .22);
    final line = Paint()
      ..color = const Color(0x326bd5c8)
      ..strokeWidth = 1
      ..style = PaintingStyle.stroke;
    canvas.save();
    canvas.translate(origin.dx, origin.dy);
    canvas.rotate(-.44);
    for (final radius in [35.0, 54.0, 77.0, 104.0]) {
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset.zero,
          width: radius * 2,
          height: radius * 1.24,
        ),
        line,
      );
    }
    final dots = Paint()..color = const Color(0x8589e4d8);
    canvas.drawCircle(const Offset(35, 0), 2.5, dots);
    canvas.drawCircle(const Offset(-72, 18), 1.6, dots);
    canvas.drawCircle(const Offset(68, 27), 2.0, dots);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_OrbitArt oldDelegate) => false;
}
