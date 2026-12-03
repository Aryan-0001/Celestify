import 'package:celestify_features/stacking/stacking_screen.dart';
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
}
