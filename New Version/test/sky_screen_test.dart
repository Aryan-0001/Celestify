import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:celestify_features/sky/sky_screen.dart';

void main() {
  testWidgets(
    'search a real star, inspect coordinates and edit observing location',
    (tester) async {
      await tester.pumpWidget(const MaterialApp(home: SkyScreen()));
      // Let the asynchronous asset load complete without waiting for the live clock.
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 120));
      });
      await tester.pump();
      expect(find.text('Sky'), findsOneWidget);
      expect(find.text('New Delhi (default)'), findsOneWidget);

      await tester.tap(find.byTooltip('Search sky objects'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Sirius');
      await tester.pump();
      await tester.tap(find.text('Sirius').first);
      await tester.pumpAndSettle();
      expect(find.text('Sirius'), findsOneWidget);
      expect(find.textContaining(RegExp(r'Alt -?\d')), findsOneWidget);
      expect(find.textContaining(RegExp(r'Az \d')), findsOneWidget);

      await tester.tap(find.byTooltip('Search sky objects'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'NGC 0224');
      await tester.pump();
      await tester.tap(find.text('Andromeda Galaxy').first);
      await tester.pumpAndSettle();
      expect(find.text('Andromeda Galaxy'), findsOneWidget);

      await tester.tap(find.byTooltip('Set observer location'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, '91');
      await tester.tap(find.text('Apply location'));
      await tester.pump();
      expect(find.text('Enter a number from −90 to 90.'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField).first, '-33.87');
      await tester.enterText(find.byType(TextFormField).last, '151.21');
      await tester.tap(find.text('Apply location'));
      await tester.pumpAndSettle();
      expect(find.text('-33.870°, 151.210°'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
    },
  );
}
