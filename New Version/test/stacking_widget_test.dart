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
    for (final label in ['Brighten', 'Darken', 'Overlay', 'Average']) {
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
