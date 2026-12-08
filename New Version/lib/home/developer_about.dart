import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

final developerInstagram = Uri.https('www.instagram.com', '/astro_.0101/');

const _intro =
    "Hey there! I'm a developer passionate about astronomy and astrophotography. "
    "Celestify is where my love for technology meets the cosmos. ";
const _follow =
    ' Follow me on Instagram @astro_.0101 for more celestial adventures!';

class DeveloperAbout extends StatelessWidget {
  const DeveloperAbout({super.key, this.openLink});

  final Future<bool> Function(Uri)? openLink;

  Future<void> _openInstagram(BuildContext context) async {
    try {
      final opened = openLink != null
          ? await openLink!(developerInstagram)
          : await launchUrl(
              developerInstagram,
              mode: LaunchMode.externalApplication,
            );
      if (opened) return;
    } catch (_) {
      // The handle is still available for copying if no browser can open it.
    }
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Couldn’t open Instagram. Look for @astro_.0101.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('About the Developer')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(
              padding: const EdgeInsets.all(20),
              shrinkWrap: true,
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.auto_awesome, color: colors.primary),
                        const SizedBox(height: 16),
                        Text.rich(
                          TextSpan(
                            children: [
                              const TextSpan(text: _intro),
                              // Draw the Milky Way emoji locally so About doesn't
                              // trigger Flutter Web's remote emoji font fallback.
                              WidgetSpan(
                                alignment: PlaceholderAlignment.middle,
                                child: ExcludeSemantics(
                                  child: SizedBox.square(
                                    dimension: MediaQuery.textScalerOf(
                                      context,
                                    ).scale(17),
                                    child: const CustomPaint(
                                      painter: _MilkyWayMark(),
                                    ),
                                  ),
                                ),
                              ),
                              const TextSpan(text: _follow),
                            ],
                          ),
                          semanticsLabel: '$_intro🌌$_follow',
                          style: theme.textTheme.bodyLarge?.copyWith(
                            height: 1.55,
                          ),
                        ),
                        const SizedBox(height: 20),
                        OutlinedButton.icon(
                          onPressed: () => _openInstagram(context),
                          icon: const SizedBox.square(
                            dimension: 20,
                            child: CustomPaint(painter: _InstagramMark()),
                          ),
                          label: const Text('@astro_.0101'),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _InstagramMark extends CustomPainter {
  const _InstagramMark();

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final ink = Paint()
      ..color = const Color(0xffb9aaff)
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * .085;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(s * .09, s * .09, s * .82, s * .82),
        Radius.circular(s * .23),
      ),
      ink,
    );
    canvas.drawCircle(Offset(s * .5, s * .5), s * .19, ink);
    ink.style = PaintingStyle.fill;
    canvas.drawCircle(Offset(s * .74, s * .26), s * .054, ink);
  }

  @override
  bool shouldRepaint(_InstagramMark oldDelegate) => false;
}

class _MilkyWayMark extends CustomPainter {
  const _MilkyWayMark();

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final ink = Paint()..color = const Color(0xff392954);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(s * .18)),
      ink,
    );
    canvas.save();
    canvas.translate(s * .5, s * .5);
    canvas.rotate(-.59);
    ink.color = const Color(0xffae91ed);
    canvas.drawOval(
      Rect.fromCenter(center: Offset.zero, width: s * .93, height: s * .41),
      ink,
    );
    ink.color = const Color(0xfffae0fd);
    canvas.drawOval(
      Rect.fromCenter(center: Offset.zero, width: s * .69, height: s * .15),
      ink,
    );
    canvas.restore();
    canvas.drawCircle(Offset(s * .22, s * .25), s * .055, ink);
    canvas.drawCircle(Offset(s * .77, s * .77), s * .045, ink);
  }

  @override
  bool shouldRepaint(_MilkyWayMark oldDelegate) => false;
}
