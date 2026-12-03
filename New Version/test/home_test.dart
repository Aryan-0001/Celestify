import 'package:celestify_features/main.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('both tools fit a 360-pixel mobile viewport', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 640);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const CelestifyFeaturesApp());
    await tester.pumpAndSettle();

    expect(find.text('Sky'), findsOneWidget);
    expect(find.text('Stacking'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
