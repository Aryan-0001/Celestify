import 'package:celestify_features/stacking/stacking_screen.dart';
import 'package:celestify_features/ui/celestify_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('shows real stack modes and can select synthetic exposures', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: StackingScreen()));
    final stack = find.widgetWithText(FilledButton, 'Align and stack');
    expect(tester.widget<FilledButton>(stack).onPressed, isNull);

    await tester.tap(find.text('Try synthetic demo'));
    await tester.pumpAndSettle();
    expect(find.text('3 frames selected'), findsOneWidget);
    expect(find.text('Synthetic exposure 1.png'), findsOneWidget);
    for (final label in [
      'Brighten',
      'Darken',
      'Overlay',
      'Average',
      'Clean Average',
    ]) {
      expect(find.widgetWithText(ChoiceChip, label), findsOneWidget);
    }
    expect(tester.widget<FilledButton>(stack).onPressed, isNotNull);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Overlay'));
    await tester.pumpAndSettle();
    expect(
      find.text('Apply contrast overlay in the displayed frame order.'),
      findsOneWidget,
    );
  });
  testWidgets('runs a clean demo and identifies every merged frame', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(900, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(home: StackingScreen()));
    await tester.tap(find.text('Try synthetic demo'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Clean Average'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Align and stack'));
    await tester.pump();

    final summary = find.textContaining('Merged 3 of 3 frames');
    // On native Flutter, the production engine completes in its own isolate.
    for (
      var attempt = 0;
      attempt < 100 && summary.evaluate().isEmpty;
      attempt++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(summary, findsOneWidget);
    expect(find.text('Reference: Synthetic exposure 1.png'), findsOneWidget);
    expect(find.text('Save stacked PNG'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);

    await tester.tap(find.text('Frame details'));
    await tester.pumpAndSettle();
    expect(find.text('2. Synthetic exposure 2.png'), findsOneWidget);
    expect(find.text('3. Synthetic exposure 3.png'), findsOneWidget);
    expect(find.textContaining('stars matched'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('large text keeps stack controls reachable on a compact phone', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 540));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: celestifyTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: const StackingScreen(),
      ),
    );
    final scrollable = find.byType(Scrollable);
    Future<void> reveal(Finder finder) async {
      await tester.scrollUntilVisible(finder, 100, scrollable: scrollable);
      await tester.pumpAndSettle();
      expect(finder.hitTestable(), findsOneWidget);
    }

    final demo = find.text('Try synthetic demo');
    await reveal(demo);
    await tester.tap(demo);
    await tester.pumpAndSettle();
    final overlay = find.text('Overlay');
    await reveal(overlay);
    await tester.tap(overlay);
    await tester.pumpAndSettle();
    final blend = find.widgetWithText(ChoiceChip, 'Overlay');
    expect(tester.widget<ChoiceChip>(blend).selected, isTrue);
    final stack = find.text('Align and stack');
    await reveal(stack);
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Align and stack'),
          )
          .onPressed,
      isNotNull,
    );
    expect(tester.takeException(), isNull);
  });
}
