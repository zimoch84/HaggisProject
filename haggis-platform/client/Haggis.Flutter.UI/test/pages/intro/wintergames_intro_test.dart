import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:haggis_flutter/app/app_build_info.dart';
import 'package:haggis_flutter/pages/intro/wintergames_intro.dart';

void main() {
  testWidgets('plays fully, ignores taps and finishes exactly once', (
    tester,
  ) async {
    var finishes = 0;
    await tester.pumpWidget(
      MaterialApp(home: WintergamesIntro(onFinished: () => finishes++)),
    );
    await tester.pump();
    await tester.tapAt(const Offset(20, 20));
    await tester.pump(const Duration(milliseconds: 2799));
    expect(finishes, 0);
    // Allow the next display frame at the animation boundary.
    await tester.pump(const Duration(milliseconds: 17));
    expect(finishes, 1);
    await tester.tapAt(const Offset(20, 20));
    await tester.pump(const Duration(seconds: 1));
    expect(finishes, 1);
    expect(tester.takeException(), isNull);
  });

  for (final size in [const Size(640, 360), const Size(1920, 1080)]) {
    testWidgets('renders every animation phase at $size', (tester) async {
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(const MaterialApp(home: WintergamesIntro()));
      for (var i = 0; i < 56; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        expect(tester.takeException(), isNull);
      }
      final composition = tester.getRect(find.byType(FittedBox).first);
      expect(composition.left, greaterThanOrEqualTo(0));
      expect(composition.top, greaterThanOrEqualTo(0));
      expect(composition.right, lessThanOrEqualTo(size.width));
      expect(composition.bottom, lessThanOrEqualTo(size.height));
    });
  }

  testWidgets('disposing during playback does not finish or throw', (
    tester,
  ) async {
    var finishes = 0;
    await tester.pumpWidget(
      MaterialApp(home: WintergamesIntro(onFinished: () => finishes++)),
    );
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 4));
    expect(finishes, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('replaces intro with destination and cannot navigate back', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: WintergamesIntro(nextScreen: Scaffold(body: Text('Destination'))),
      ),
    );
    await tester.pump(const Duration(milliseconds: 2800));
    await tester.pumpAndSettle();
    expect(find.byType(WintergamesIntro), findsNothing);
    expect(find.text('Destination'), findsOneWidget);
    expect(
      Navigator.of(tester.element(find.text('Destination'))).canPop(),
      isFalse,
    );
  });

  testWidgets('build label is read from bundled pubspec', (tester) async {
    await AppBuildInfo.load();
    expect(AppBuildInfo.displayLabel, 'ui-20261125-032');
  });
}
