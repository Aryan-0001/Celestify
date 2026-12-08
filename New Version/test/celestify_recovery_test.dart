import 'package:celestify_features/ui/celestify_recovery.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('a build failure offers a clean return and a private report', (
    tester,
  ) async {
    final previousBuilder = ErrorWidget.builder;
    final bindingHandler = FlutterError.onError;
    var appBuilds = 0;
    String? clipboard;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        clipboard = (call.arguments as Map)['text'] as String;
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );

    await tester.pumpWidget(
      CelestifyRecoveryHost(
        buildApp: (observer) {
          final fail = appBuilds++ == 0;
          return MaterialApp(
            navigatorObservers: [observer],
            home: fail
                ? Builder(
                    builder: (_) => throw StateError('private coordinates'),
                  )
                : const Scaffold(body: Text('Healthy Home')),
          );
        },
      ),
    );
    expect(tester.takeException(), isStateError);
    await tester.pumpAndSettle();
    expect(find.text('Return to Home'), findsOneWidget);
    expect(clipboard, isNull);
    await tester.tap(find.text('Copy diagnostic details'));
    await tester.pumpAndSettle();
    expect(clipboard, contains('StateError'));
    expect(clipboard, contains('open home'));
    expect(clipboard, isNot(contains('private coordinates')));
    await tester.tap(find.text('Return to Home'));
    await tester.pumpAndSettle();
    expect(find.text('Healthy Home'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    expect(identical(ErrorWidget.builder, previousBuilder), isTrue);
    expect(identical(FlutterError.onError, bindingHandler), isTrue);
  });

  testWidgets(
    'the known framework assertion is handled even without a failed build',
    (tester) async {
      await tester.pumpWidget(
        CelestifyRecoveryHost(
          buildApp: (_) => const MaterialApp(home: Scaffold(body: Text('Sky'))),
        ),
      );
      FlutterError.reportError(
        FlutterErrorDetails(exception: AssertionError('_dependents.isEmpty')),
      );
      expect(tester.takeException(), isA<AssertionError>());
      await tester.pumpAndSettle();
      expect(find.text('Return to Home'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
