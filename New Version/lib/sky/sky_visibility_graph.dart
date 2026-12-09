import 'package:flutter/material.dart';

import 'observing_window.dart';

String observingClock(BuildContext context, DateTime instant) {
  final local = instant.toLocal();
  return MaterialLocalizations.of(context).formatTimeOfDay(
    TimeOfDay.fromDateTime(local),
    alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
  );
}

String observingDateTime(BuildContext context, DateTime instant) {
  final local = instant.toLocal();
  return '${MaterialLocalizations.of(context).formatShortDate(local)} '
      '${observingClock(context, instant)}';
}

String observingRange(BuildContext context, DateTime from, DateTime to) {
  final a = from.toLocal(), b = to.toLocal();
  return '${observingDateTime(context, from)} to '
      '${DateUtils.isSameDay(a, b) ? observingClock(context, to) : observingDateTime(context, to)}';
}

class AstronomicalTwilightSummary extends StatelessWidget {
  const AstronomicalTwilightSummary({super.key, required this.schedule});
  final TwilightSchedule schedule;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('Astronomical twilight', style: theme.textTheme.titleSmall),
        const SizedBox(height: 4),
        if (schedule.events.isEmpty)
          Text(
            schedule.darkThroughout
                ? 'Astronomically dark throughout this 24-hour window.'
                : 'No astronomical twilight crossings in this window.',
          )
        else
          for (final event in schedule.events)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                '${event.kind.label}: ${observingDateTime(context, event.time)}',
                style: theme.textTheme.bodySmall,
              ),
            ),
      ],
    );
  }
}

/// Night-long elevation plot. Dates/times on the axis are device local.
class SkyVisibilityGraph extends StatelessWidget {
  const SkyVisibilityGraph({super.key, required this.window});
  final ObservingWindow window;

  @override
  Widget build(BuildContext context) {
    final samples = window.samples;
    if (samples.length < 2) return const SizedBox.shrink();
    final first = samples.first.time, last = samples.last.time;
    final mid = first.add(last.difference(first) ~/ 2);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = window.twilight?.darkPeriods;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('Altitude over 24 hours', style: theme.textTheme.titleSmall),
        const SizedBox(height: 6),
        Semantics(
          label:
              'Altitude graph. Highest point ${window.peak.altitude.toStringAsFixed(1)} '
              'degrees at ${observingDateTime(context, window.peak.time)}. '
              'The horizon is zero degrees.',
          image: true,
          child: Row(
            children: [
              SizedBox(
                height: 140,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    for (final label in ['90°', '0°', '−90°'])
                      Text(label, style: theme.textTheme.labelSmall),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: SizedBox(
                  height: 140,
                  child: CustomPaint(
                    painter: _AltitudePainter(
                      window: window,
                      surface: colors.surfaceContainerHighest,
                      grid: colors.outline,
                      curve: colors.primary,
                      darkness: colors.tertiary.withValues(alpha: .19),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 8,
            children: [
              for (final time in [first, mid, last])
                Text(
                  observingClock(context, time),
                  style: theme.textTheme.labelSmall,
                ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        Text(
          dark == null
              ? 'Device-local time · darkness unavailable'
              : dark.isEmpty
              ? 'Device-local time · no astronomical darkness'
              : 'Device-local time · shaded when the Sun is below −18°',
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }
}

class _AltitudePainter extends CustomPainter {
  const _AltitudePainter({
    required this.window,
    required this.surface,
    required this.grid,
    required this.curve,
    required this.darkness,
  });

  final ObservingWindow window;
  final Color surface, grid, curve, darkness;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final samples = window.samples;
    final start = samples.first.time;
    final duration = samples.last.time.difference(start).inMicroseconds;
    if (duration <= 0) return;
    double x(DateTime instant) =>
        (instant.difference(start).inMicroseconds / duration).clamp(0, 1) *
        size.width;
    double y(double degrees) =>
        (90 - degrees.clamp(-90, 90)) / 180 * (size.height - 8) + 4;
    final border = RRect.fromRectAndRadius(rect, const Radius.circular(6));
    canvas.save();
    canvas.clipRRect(border);
    canvas.drawRect(rect, Paint()..color = surface);
    for (final period
        in window.twilight?.darkPeriods ?? const <DarkObservingPeriod>[]) {
      canvas.drawRect(
        Rect.fromLTRB(x(period.start), 0, x(period.end), size.height),
        Paint()..color = darkness,
      );
    }
    for (final altitude in [60.0, 30.0, 0.0, -30.0, -60.0]) {
      canvas.drawLine(
        Offset(0, y(altitude)),
        Offset(size.width, y(altitude)),
        Paint()
          ..color = grid.withValues(alpha: altitude == 0 ? .92 : .23)
          ..strokeWidth = altitude == 0 ? 1.4 : 1,
      );
    }
    final path = Path()
      ..moveTo(x(samples.first.time), y(samples.first.altitude));
    for (final sample in samples.skip(1)) {
      path.lineTo(x(sample.time), y(sample.altitude));
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = curve
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
    canvas.drawCircle(
      Offset(x(window.peak.time), y(window.peak.altitude)),
      3,
      Paint()..color = curve,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _AltitudePainter oldDelegate) =>
      window != oldDelegate.window ||
      surface != oldDelegate.surface ||
      grid != oldDelegate.grid ||
      curve != oldDelegate.curve ||
      darkness != oldDelegate.darkness;
}
