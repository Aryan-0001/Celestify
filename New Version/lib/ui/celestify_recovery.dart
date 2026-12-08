import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

/// Keeps a bad route from stranding the user, while preserving Flutter's
/// normal error logging and the user's saved preferences. Nothing is sent.
class CelestifyRecoveryHost extends StatefulWidget {
  const CelestifyRecoveryHost({super.key, required this.buildApp});

  final Widget Function(NavigatorObserver observer) buildApp;

  @override
  State<CelestifyRecoveryHost> createState() => _CelestifyRecoveryHostState();
}

class _CelestifyRecoveryHostState extends State<CelestifyRecoveryHost> {
  final _trace = _RouteTrace();
  late final Widget Function(FlutterErrorDetails) _previousBuilder;
  late final void Function(FlutterErrorDetails)? _previousOnError;
  late final Widget Function(FlutterErrorDetails) _safeBuilder;
  late final void Function(FlutterErrorDetails) _frameworkError;
  bool _scheduled = false;
  String? _report;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _previousBuilder = ErrorWidget.builder;
    _previousOnError = FlutterError.onError;
    _safeBuilder = (details) {
      _recoverAfterFrame(details);
      // Build the standalone recovery route after this frame, not inside
      // the tree Flutter is unwinding.
      return const ColoredBox(
        color: Color(0xff101116),
        child: SizedBox.shrink(),
      );
    };
    _frameworkError = (details) {
      final error = details.exception;
      if (error is AssertionError &&
          error.message.toString().contains('_dependents.isEmpty')) {
        // This assertion can also surface during frame finalization, when
        // ErrorWidget.builder may not be called.
        _recoverAfterFrame(details);
      }
      _previousOnError?.call(details);
    };
    ErrorWidget.builder = _safeBuilder;
    FlutterError.onError = _frameworkError;
  }

  void _recoverAfterFrame(FlutterErrorDetails details) {
    if (_scheduled || _report != null || !mounted) return;
    _scheduled = true;
    final report = _trace.report(details);
    final scheduler = SchedulerBinding.instance;
    scheduler.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() {
        _scheduled = false;
        _report = report;
      });
    });
    scheduler.ensureVisualUpdate();
  }

  @override
  void dispose() {
    if (identical(ErrorWidget.builder, _safeBuilder)) {
      ErrorWidget.builder = _previousBuilder;
    }
    if (identical(FlutterError.onError, _frameworkError)) {
      FlutterError.onError = _previousOnError;
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_report case final report?) {
      return _RecoveryPage(
        report: report,
        onReturn: () => setState(() {
          _trace.clear();
          _generation++;
          _report = null;
        }),
      );
    }
    return KeyedSubtree(
      key: ValueKey(_generation),
      child: widget.buildApp(_trace),
    );
  }
}

class _RouteTrace extends NavigatorObserver {
  final _events = <String>[];

  void clear() => _events.clear();

  void _add(String operation, Route<dynamic> route) {
    final type = route.runtimeType.toString();
    final name = switch (route.settings.name) {
      '/' => 'home',
      '/sky' => 'sky',
      '/stacking' => 'stacking',
      '/about' => 'about',
      _ when type.contains('Search') => 'search',
      _ when type.contains('BottomSheet') => 'details sheet',
      _ when type.contains('Dialog') => 'dialog',
      _ => 'overlay',
    };
    if (_events.length == 8) _events.removeAt(0);
    _events.add('$operation $name');
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _add('open', route);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _add('close', route);

  String report(FlutterErrorDetails details) {
    final exception = details.exception;
    final signature =
        exception is AssertionError &&
            exception.message.toString().contains('_dependents.isEmpty')
        ? 'Flutter assertion: _dependents.isEmpty'
        : 'Flutter UI error: ${exception.runtimeType}';
    final frames = (details.stack?.toString().split('\n') ?? const <String>[])
        .where(
          (line) =>
              line.contains('(package:celestify_features/') ||
              line.contains('(package:flutter/'),
        )
        .take(14);
    // Never include route arguments, query strings, coordinates, photos,
    // device identifiers, exception text, or local paths in the report.
    return [
      'Celestify UI report',
      signature,
      'Navigation: ${_events.isEmpty ? 'unknown' : _events.join(' → ')}',
      ...frames,
    ].join('\n');
  }
}

class _RecoveryPage extends StatelessWidget {
  const _RecoveryPage({required this.report, required this.onReturn});

  final String report;
  final VoidCallback onReturn;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true),
      home: Builder(
        builder: (pageContext) => Scaffold(
          backgroundColor: const Color(0xff101116),
          body: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.refresh, size: 42),
                    const SizedBox(height: 16),
                    const Text(
                      'Celestify couldn’t open this view',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 22),
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'Return to Home to keep using the app. Saved settings are unchanged.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 18),
                    FilledButton(
                      onPressed: onReturn,
                      child: const Text('Return to Home'),
                    ),
                    TextButton(
                      onPressed: () async {
                        final messenger = ScaffoldMessenger.of(pageContext);
                        try {
                          await Clipboard.setData(ClipboardData(text: report));
                          if (messenger.mounted) {
                            messenger.showSnackBar(
                              const SnackBar(
                                content: Text('Copied. Nothing was sent.'),
                              ),
                            );
                          }
                        } catch (_) {
                          if (messenger.mounted) {
                            messenger.showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Could not access the clipboard.',
                                ),
                              ),
                            );
                          }
                        }
                      },
                      child: const Text('Copy diagnostic details'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
