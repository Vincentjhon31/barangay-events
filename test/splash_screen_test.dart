import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eCalendar/liquid_glass_components.dart';
import 'package:eCalendar/splash_screen.dart';
import 'package:eCalendar/theme_controller.dart';

void main() {
  Widget app() => const MaterialApp(home: Scaffold(body: Text('the app')));

  Widget gate(Future<Widget> Function() bootstrap, {ThemeController? controller}) => SplashGate(
        bootstrap: bootstrap,
        themeController: controller ?? ThemeController(),
        buildTheme: (brightness, season) => ThemeData(brightness: brightness),
      );

  /// Up to the moment the splash's clock starts (tests never report a
  /// first frame as drawn, so it starts after [SplashScreen.startWait]).
  Future<void> untilStarted(WidgetTester tester) async {
    await tester.pump(SplashScreen.startWait + const Duration(milliseconds: 10));
    await tester.pump();
    await tester.pump();
  }

  testWidgets('starts the app only once the splash is playing', (tester) async {
    var started = false;
    await tester.pumpWidget(gate(() async {
      started = true;
      return app();
    }));
    await tester.pump();
    expect(started, isFalse);

    await untilStarted(tester);
    expect(started, isTrue);
    // Ready, but not built while the intro plays (building it would stall
    // the animation).
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('the app'), findsNothing);

    await tester.pump(SplashScreen.intro);
    // Built under the still splash, which fades once it has drawn.
    expect(find.text('the app'), findsOneWidget);
    expect(find.byType(SplashScreen), findsOneWidget);
    await tester.pump();
    await tester.pump();
    await tester.pump(SplashScreen.fadeOut + const Duration(milliseconds: 50));
    expect(find.byType(SplashScreen), findsNothing);
    expect(find.text('the app'), findsOneWidget);
  });

  testWidgets('waits for a slow start-up, with a loading bar', (tester) async {
    final ready = Completer<Widget>();
    await tester.pumpWidget(gate(() => ready.future));
    await untilStarted(tester);

    await tester.pump(SplashScreen.intro + const Duration(seconds: 2));
    expect(find.byType(SplashScreen), findsOneWidget);
    expect(find.text('the app'), findsNothing);

    ready.complete(app());
    await tester.pump();
    await tester.pump(SplashScreen.fadeOut + const Duration(milliseconds: 50));
    // The loading bar's own fade (AnimatedOpacity) settles too.
    await tester.pumpAndSettle();
    expect(find.byType(SplashScreen), findsNothing);
    expect(find.text('the app'), findsOneWidget);
  });

  testWidgets('a tap skips the intro', (tester) async {
    await tester.pumpWidget(gate(() async => app()));
    await untilStarted(tester);
    await tester.tap(find.byType(SplashScreen));
    await tester.pump();
    await tester.pump();
    await tester.pump(SplashScreen.fadeOut + const Duration(milliseconds: 50));
    expect(find.byType(SplashScreen), findsNothing);
  });

  testWidgets('says so when start-up fails', (tester) async {
    await tester.pumpWidget(gate(() async => throw StateError('offline')));
    await untilStarted(tester);
    await tester.pump(SplashScreen.intro + const Duration(milliseconds: 20));
    expect(tester.takeException(), isA<StateError>());
    expect(find.textContaining('could not start'), findsOneWidget);
  });

  testWidgets("follows the person's theme, style and language", (tester) async {
    final controller = ThemeController(
      initial: ThemeMode.light,
      initialStyle: UiStyle.solid,
      initialLanguage: 'fil',
    );
    await tester.pumpWidget(gate(() => Completer<Widget>().future, controller: controller));
    await untilStarted(tester);
    await tester.pump(SplashScreen.intro);

    final context = tester.element(find.byType(SplashScreen));
    expect(Theme.of(context).brightness, Brightness.light);
    expect(AppStyleScope.of(context), UiStyle.solid);
    expect(find.text('Mga kaganapan sa komunidad, makikita agad.'), findsOneWidget);
  });

  testWidgets('fits a small phone with large text', (tester) async {
    tester.view.physicalSize = const Size(320, 560);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MediaQuery(
      data: const MediaQueryData(size: Size(320, 560), textScaler: TextScaler.linear(1.6)),
      child: gate(() => Completer<Widget>().future),
    ));
    await untilStarted(tester);
    await tester.pump(SplashScreen.intro + const Duration(milliseconds: 20));
    expect(tester.takeException(), isNull);
  });
}
