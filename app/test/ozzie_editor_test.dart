import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wearable_companion/core/demo/demo_overrides.dart';
import 'package:wearable_companion/data/game_repository.dart';
import 'package:wearable_companion/features/play/domain/game.dart';
import 'package:wearable_companion/features/play/domain/ozzie_look.dart';
import 'package:wearable_companion/features/play/ozzie/ozzie_editor_screen.dart';
import 'package:wearable_companion/features/play/ozzie/ozzie_painter.dart';
import 'package:wearable_companion/features/play/ozzie/ozzie_view.dart';
import 'package:wearable_companion/main.dart';

class _FailingGameRepository extends DemoGameRepository {
  @override
  Future<void> setCharacter(String name, OzzieLook look) async => throw Exception('offline');
}

void main() {
  Future<void> openEditor(WidgetTester tester, {GameRepository? repository}) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        ...demoOverrides(game: repository),
        ambientMotionProvider.overrideWithValue(false),
      ],
      child: const HealthCompanionApp(),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(
      of: find.byType(NavigationBar),
      matching: find.text('Play'),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Customize'));
    await tester.pumpAndSettle();
  }

  OzzieLook shownLook(WidgetTester tester) =>
      tester.widget<OzzieView>(find.byType(OzzieView)).look;

  FilledButton saveButton(WidgetTester tester) =>
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Save'));

  testWidgets('a new name and look are previewed, saved and shown on Play', (tester) async {
    final repository = DemoGameRepository();
    await openEditor(tester, repository: repository);
    expect(saveButton(tester).onPressed, isNull);

    await tester.enterText(find.byType(TextField), '  Bolt ');
    await tester.tap(find.bySemanticsLabel('Skin: Brown'));
    await tester.tap(find.text('Curly'));
    await tester.pumpAndSettle();
    const wanted = OzzieLook(skin: OzzieSkin.brown, hair: OzzieHair.curly);
    expect(shownLook(tester), wanted);

    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Bolt is sleepy'), findsOneWidget);
    expect(shownLook(tester), wanted);
    final saved = await repository.fetchGame('demo', DateTime(2026, 12, 3));
    expect((saved.name, saved.look), ('Bolt', wanted));
  });

  testWidgets('an empty or too long name cannot be saved', (tester) async {
    await openEditor(tester);
    await tester.enterText(find.byType(TextField), '   ');
    await tester.pump();
    expect(find.text('Enter a name'), findsOneWidget);
    expect(saveButton(tester).onPressed, isNull);

    // Four visible characters, 28 code points.
    await tester.enterText(find.byType(TextField), '👨‍👩‍👧‍👦' * 4);
    await tester.pump();
    expect(find.text('This name is too long'), findsOneWidget);
    expect(saveButton(tester).onPressed, isNull);
  });

  testWidgets('a failed save keeps the edits', (tester) async {
    await openEditor(tester, repository: _FailingGameRepository());
    await tester.tap(find.text('Spiky'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not save the new look'), findsOneWidget);
    expect(shownLook(tester).hair, OzzieHair.spiky);
    expect(saveButton(tester).onPressed, isNotNull);
  });

  testWidgets('leaving with unsaved changes asks first', (tester) async {
    await openEditor(tester);
    await tester.tap(find.text('Long'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();
    expect(shownLook(tester).hair, OzzieHair.long);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(find.text('Ozzie is sleepy'), findsOneWidget);
    expect(shownLook(tester), const OzzieLook());
  });

  testWidgets('leaving without changes does not ask', (tester) async {
    await openEditor(tester);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Discard changes?'), findsNothing);
    expect(find.text('Ozzie is sleepy'), findsOneWidget);
  });

  testWidgets('the original look is one tap away', (tester) async {
    await openEditor(tester);
    await tester.tap(find.text('Bun'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Back to the original look'));
    await tester.pumpAndSettle();
    expect(shownLook(tester), const OzzieLook());
  });

  testWidgets('fits a small phone with the keyboard open', (tester) async {
    // On its own: the app's other tabs are not what this checks.
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        ...demoOverrides(),
        gameProvider.overrideWith((ref) async => GameState(today: DateTime(2026, 12, 3))),
        ambientMotionProvider.overrideWithValue(false),
      ],
      child: const MaterialApp(home: OzzieEditorScreen()),
    ));
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 260);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(TextField).hitTestable(), findsOneWidget);
  });

  test('looks survive saving and fit the database column', () {
    expect(const OzzieLook().key, 'default');
    final random = Random(7);
    for (var i = 0; i < 300; i++) {
      final look = OzzieLook.random(random);
      expect(OzzieLook.parse(look.key), look);
      expect(look.key.length, lessThanOrEqualTo(32));
    }
    // Stored codes must keep their meaning in later versions.
    expect(
      OzzieLook.parse('v1:421021345'),
      const OzzieLook(
        skin: OzzieSkin.brown,
        hair: OzzieHair.long,
        hairColor: OzzieHairColor.black,
        facialHair: OzzieFacialHair.beard,
        headwear: OzzieHeadwear.cap,
        headwearColor: OzzieGearColor.blue,
        shirt: OzzieGearColor.purple,
        shoes: OzzieGearColor.pink,
      ),
    );
  });

  test('unknown or broken codes fall back to the original look', () {
    for (final key in [null, 3, '', 'default', 'v2:000', 'v1:', 'v1:zzzzzzzzz', 'v1:-_ é']) {
      expect(OzzieLook.parse(key), const OzzieLook(), reason: '$key');
    }
    expect(OzzieLook.parse('v1:z1'), const OzzieLook(hair: OzzieHair.curly));
  });

  test('every option paints in every mood', () {
    const own = OzzieLook();
    final looks = [
      for (final hair in OzzieHair.values)
        for (final headwear in OzzieHeadwear.values) own.copyWith(hair: hair, headwear: headwear),
      for (final eyewear in OzzieEyewear.values)
        for (final facialHair in OzzieFacialHair.values)
          own.copyWith(eyewear: eyewear, facialHair: facialHair),
    ];
    for (final look in looks) {
      for (final mood in OzzieMood.values) {
        final recorder = ui.PictureRecorder();
        OzziePainter(mood: mood, seconds: 0.37, level: 12, look: look)
            .paint(Canvas(recorder), const Size(120, 150));
        recorder.endRecording().dispose();
      }
    }
  });
}
