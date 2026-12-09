import 'package:flutter/material.dart';

import 'home/developer_about.dart';
import 'home/tonight_preview.dart';
import 'sky/observer_location.dart';
import 'sky/sky_screen.dart';
import 'sky/sky_visibility_graph.dart';
import 'sky/tonight.dart';
import 'stacking/stacking_screen.dart';
import 'ui/celestify_recovery.dart';
import 'ui/celestify_theme.dart';
import 'ui/sky_night_vision.dart';

void main() => runApp(
  CelestifyRecoveryHost(
    buildApp: (observer) => CelestifyFeaturesApp(recoveryObserver: observer),
  ),
);

class CelestifyFeaturesApp extends StatelessWidget {
  const CelestifyFeaturesApp({super.key, this.recoveryObserver});

  final NavigatorObserver? recoveryObserver;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Celestify',
      debugShowCheckedModeBanner: false,
      theme: celestifyTheme(),
      builder: (context, child) => SkyNightVision(child: child!),
      navigatorObservers: [if (recoveryObserver != null) recoveryObserver!],
      routes: {
        '/': (_) => const CelestifyHome(),
        '/sky': (context) {
          final target = ModalRoute.settingsOf(context)?.arguments;
          return SkyScreen(
            startExpanded: true,
            initialTarget: target is TonightTarget ? target : null,
          );
        },
        '/about': (_) => const DeveloperAbout(),
        '/stacking': (_) => const StackingScreen(),
      },
    );
  }
}

class CelestifyHome extends StatefulWidget {
  const CelestifyHome({super.key, this.loadTonight = loadTonightPreview});

  final Future<TonightPreview> Function() loadTonight;

  @override
  State<CelestifyHome> createState() => _CelestifyHomeState();
}

class _CelestifyHomeState extends State<CelestifyHome>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        ModalRoute.of(context)?.isCurrent == true) {
      _refresh();
    }
  }

  late Future<TonightPreview> _preview = widget.loadTonight();

  void _refresh() {
    final refreshed = widget.loadTonight();
    setState(() {
      _preview = refreshed;
    });
  }

  Future<void> _openSky([TonightTarget? target]) async {
    await Navigator.of(context).pushNamed('/sky', arguments: target);
    if (mounted) _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Celestify'),
        systemOverlayStyle: SkyNightVision.of(context)?.value == true
            ? skyNightSystemBars
            : null,
      ),
      drawer: Drawer(
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 20),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 18),
                child: Text('Celestify', style: theme.textTheme.titleLarge),
              ),
              if (SkyNightVision.of(context) case final night?)
                SwitchListTile(
                  secondary: const Icon(Icons.nightlight_outlined),
                  title: const Text('Red night vision'),
                  value: night.value,
                  onChanged: (value) => night.value = value,
                ),
              ListTile(
                leading: const Icon(Icons.info_outline),
                title: const Text('About the Developer'),
                onTap: () {
                  final navigator = Navigator.of(context);
                  navigator.pop();
                  navigator.pushNamed('/about');
                },
              ),
            ],
          ),
        ),
      ),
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
                      onTap: _openSky,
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
                          Expanded(
                            child: _HomeHero(
                              preview: _preview,
                              openTarget: _openSky,
                              retry: _refresh,
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(child: tools),
                        ],
                      )
                    else ...[
                      _HomeHero(
                        preview: _preview,
                        openTarget: _openSky,
                        retry: _refresh,
                      ),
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
  const _HomeHero({
    required this.preview,
    required this.openTarget,
    required this.retry,
  });

  final Future<TonightPreview> preview;
  final ValueChanged<TonightTarget> openTarget;
  final VoidCallback retry;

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
                    'OBSERVING GUIDE',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colors.primary,
                      letterSpacing: 1.8,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Tonight’s top targets',
                    style: theme.textTheme.headlineLarge,
                  ),
                  const SizedBox(height: 8),
                  FutureBuilder<TonightPreview>(
                    future: preview,
                    builder: (context, snapshot) {
                      final data = snapshot.data;
                      if (snapshot.connectionState != ConnectionState.done) {
                        return const Text('Checking your night sky…');
                      }
                      if (data == null || !data.plan.ephemerisAvailable) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Targets are unavailable right now.'),
                            TextButton(
                              onPressed: retry,
                              child: const Text('Retry'),
                            ),
                          ],
                        );
                      }
                      final location = data.location;
                      final place = location == ObserverLocation.newDelhi
                          ? 'New Delhi · Default location'
                          : '${location.latitude.toStringAsFixed(2)}°, ${location.longitude.toStringAsFixed(2)}°';
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(place, style: theme.textTheme.bodySmall),
                          if (data.plan.moon case final moon?)
                            Text(
                              'Moon: ${moon.label} · ${(moon.illumination * 100).round()}% illuminated',
                              style: theme.textTheme.bodySmall,
                            ),
                          if (data.plan.twilight case final schedule?)
                            ExpansionTile(
                              tilePadding: EdgeInsets.zero,
                              childrenPadding: const EdgeInsets.only(bottom: 8),
                              title: Text(
                                'Twilight timings',
                                style: theme.textTheme.labelLarge,
                              ),
                              expandedCrossAxisAlignment:
                                  CrossAxisAlignment.start,
                              children: [
                                AstronomicalTwilightSummary(schedule: schedule),
                              ],
                            ),
                          const SizedBox(height: 6),
                          if (data.plan.darkStart == null)
                            const Text(
                              'No astronomical darkness in the next 24 hours.',
                            )
                          else if (data.plan.targets.isEmpty)
                            const Text(
                              'No shortlisted targets reach 30° during the next dark window.',
                            )
                          else ...[
                            for (final target in data.plan.targets.take(3))
                              ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                title: Text(target.object.name),
                                isThreeLine: true,
                                subtitle: Text(
                                  'Best: ${observingDateTime(context, target.best)} · ${target.altitude.round()}° high'
                                  '\nAbove 30°: ${observingRange(context, target.start, target.end)}'
                                  '\n${target.moonPenalty >= .3 ? 'More moonlight' : 'Less moonlight'}',
                                ),
                                trailing: Icon(
                                  Icons.arrow_outward_rounded,
                                  size: 17,
                                  color: colors.primary,
                                ),
                                onTap: () => openTarget(target),
                              ),
                            Text(
                              'Visibility estimates use altitude and moonlight. Times use your device time zone; weather is not included.',
                              style: theme.textTheme.bodySmall,
                            ),
                          ],
                        ],
                      );
                    },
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
