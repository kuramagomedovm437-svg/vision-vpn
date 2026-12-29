import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vpn_app/theme/app_theme.dart';
import 'package:vpn_app/ui/games/game_2048_page.dart';
import 'package:vpn_app/ui/games/snake_page.dart';

Widget host(Widget child) => MaterialApp(
      theme: VisionTheme.build(VisionTheme.violet, Brightness.dark),
      home: child,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Future<void> phone(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2280);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
  }

  testWidgets('snake starts paused and begins on first input', (tester) async {
    await phone(tester);
    await tester.pumpWidget(host(const SnakePage()));
    await tester.pump();

    expect(find.text('Готовы?'), findsOneWidget);
    expect(find.text('Начать'), findsWidgets);

    await tester.tap(find.byIcon(Icons.keyboard_arrow_up_rounded));
    await tester.pump();
    expect(find.text('Готовы?'), findsNothing);

    // Stop the periodic ticker before the test ends.
    await tester.tap(find.text('Пауза').first);
    await tester.pump();
    expect(find.text('Пауза'), findsWidgets);
  });

  testWidgets('snake board survives swipes without errors', (tester) async {
    await phone(tester);
    await tester.pumpWidget(host(const SnakePage()));
    await tester.pump();

    await tester.drag(find.byType(CustomPaint).first, const Offset(0, -160));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('2048 moves on swipe and undo restores the score', (tester) async {
    await phone(tester);
    await tester.pumpWidget(host(const Game2048Page()));
    await tester.pump();

    await tester.drag(find.byType(AspectRatio), const Offset(-160, 0));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    expect(find.text('Отменить'), findsOneWidget);
    await tester.tap(find.text('Отменить'));
    await tester.pumpAndSettle();
    expect(find.text('Счёт: 0'), findsOneWidget);
  });
}
