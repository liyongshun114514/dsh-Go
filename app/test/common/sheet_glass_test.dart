// A sheet's glass is glass all the way: the rise, the fall and a drag blur what is behind them
// over the glass fill, from the first frame, and the content never notices. Blur is dropped only
// where the theme turns it off.
//
//   flutter test test/common/sheet_glass_test.dart

import 'package:dsh_app/ui/common/app_sheet.dart';
import 'package:dsh_app/ui/common/discard_guard.dart';
import 'package:dsh_app/ui/theme/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Counted extends StatefulWidget {
  const _Counted(this.inits);

  final List<int> inits;

  @override
  State<_Counted> createState() => _CountedState();
}

class _CountedState extends State<_Counted> {
  @override
  void initState() {
    super.initState();
    widget.inits.add(1);
  }

  @override
  Widget build(BuildContext context) => const SizedBox(height: 240);
}

Future<void> _open(
  WidgetTester tester,
  Widget Function(BuildContext) builder, {
  ThemeData? theme,
  bool highContrast = false,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: theme ?? buildLightTheme(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(highContrast: highContrast),
        child: child!,
      ),
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => showAppSheet<void>(context, builder: builder),
            child: const Text('打开'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('打开'));
  await tester.pump();
}

final _sheetBlur = find.descendant(of: find.byType(BottomSheet), matching: find.byType(BackdropFilter));

bool _blurring(WidgetTester tester) => tester.widget<BackdropFilter>(_sheetBlur).enabled;

/// The sheet never passes [GlassSurface.settled]: no opaque phase, no fade to wait for.
double? _settled(WidgetTester tester) => tester
    .widget<GlassSurface>(find.descendant(of: find.byType(BottomSheet), matching: find.byType(GlassSurface)))
    .settled;

Color _fill(WidgetTester tester) {
  final box = find.descendant(of: find.byType(BottomSheet), matching: find.byType(DecoratedBox)).first;
  return (tester.widget<DecoratedBox>(box).decoration as ShapeDecoration).color!;
}

GlassStyle _sheetStyle(WidgetTester tester) =>
    DshSurfaces.of(tester.element(find.byType(BottomSheet))).glass(GlassTier.sheet);

/// Blur on and the glass fill, whatever the sheet is doing.
void _expectGlass(WidgetTester tester, GlassStyle style, String reason) {
  expect(_blurring(tester), isTrue, reason: reason);
  expect(_fill(tester), style.fill, reason: reason);
  expect(_settled(tester), isNull, reason: reason);
}

void main() {
  testWidgets('blurs from the first frame of the rise and all the way through it', (tester) async {
    final inits = <int>[];
    await _open(tester, (_) => _Counted(inits));
    final style = _sheetStyle(tester);
    _expectGlass(tester, style, 'the frame the sheet appears in');
    for (var t = 0; t < AppMotion.sheetIn.inMilliseconds + 80; t += 40) {
      await tester.pump(const Duration(milliseconds: 40));
      _expectGlass(tester, style, 'at $t ms');
    }
    await tester.pumpAndSettle();
    _expectGlass(tester, style, 'at rest');
    expect(tester.binding.hasScheduledFrame, isFalse, reason: 'nothing is left to fade');
    expect(inits.length, 1, reason: 'the glass never changing does not rebuild what is in the sheet');
  });

  testWidgets('a drag keeps the blur, and letting go changes nothing', (tester) async {
    await _open(tester, (_) => const SizedBox(height: 240, child: Text('内容')));
    await tester.pumpAndSettle();
    final style = _sheetStyle(tester);
    _expectGlass(tester, style, 'at rest');
    final finger = await tester.startGesture(tester.getCenter(find.text('内容')));
    await finger.moveBy(const Offset(0, 30));
    await tester.pump();
    _expectGlass(tester, style, 'held under the finger');
    await finger.moveBy(const Offset(0, 10));
    await tester.pump();
    _expectGlass(tester, style, 'still dragging');
    await finger.up();
    await tester.pump();
    _expectGlass(tester, style, 'on release');
    await tester.pumpAndSettle();
    _expectGlass(tester, style, 'settled back');
  });

  testWidgets('going down it keeps blurring too', (tester) async {
    await _open(tester, (_) => const SizedBox(height: 240, child: Text('内容')));
    await tester.pumpAndSettle();
    final style = _sheetStyle(tester);
    Navigator.of(tester.element(find.text('内容'))).pop();
    await tester.pump();
    _expectGlass(tester, style, 'the first frame of the fall');
    for (var t = 40; t < AppMotion.sheetOut.inMilliseconds; t += 40) {
      await tester.pump(const Duration(milliseconds: 40));
      _expectGlass(tester, style, 'at $t ms on the way down');
    }
    await tester.pumpAndSettle();
    expect(find.text('内容'), findsNothing);
  });

  testWidgets('a held sheet under the finger blurs as well', (tester) async {
    final draft = TextEditingController(text: '未保存');
    addTearDown(draft.dispose);
    await _open(
      tester,
      (_) => DiscardGuard(
        listenable: draft,
        isDirty: () => draft.text.isNotEmpty,
        child: const SizedBox(height: 240, child: Text('内容')),
      ),
    );
    await tester.pumpAndSettle();
    final style = _sheetStyle(tester);
    _expectGlass(tester, style, 'at rest');
    final finger = await tester.startGesture(tester.getCenter(find.text('内容')));
    await finger.moveBy(const Offset(0, 30));
    await tester.pump();
    _expectGlass(tester, style, 'held under the finger');
    await finger.moveBy(const Offset(0, 10));
    await tester.pump();
    _expectGlass(tester, style, 'still held');
    await finger.up();
    await tester.pumpAndSettle();
    _expectGlass(tester, style, 'sprung back');
  });

  testWidgets('remove animations: glass from the first frame, unchanged', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await _open(tester, (_) => const SizedBox(height: 240, child: Text('内容')));
    final style = _sheetStyle(tester);
    _expectGlass(tester, style, 'the frame the sheet appears in');
    await tester.pumpAndSettle();
    _expectGlass(tester, style, 'at rest');
  });

  testWidgets('the sheet is the plain glass, moving or not', (tester) async {
    await _open(tester, (_) => const SizedBox(height: 240, child: Text('内容')));
    final glass = _sheetStyle(tester);
    final fill = find.descendant(of: find.byType(GlassSurface), matching: find.byType(DecoratedBox));
    final decoration = tester.widgetList<DecoratedBox>(fill).first.decoration as ShapeDecoration;
    expect(decoration.color, glass.fill, reason: 'mid-rise');
    await tester.pumpAndSettle();
    final atRest = tester.widgetList<DecoratedBox>(fill).first.decoration as ShapeDecoration;
    expect(atRest.color, glass.fill);
  });

  for (final highContrast in [false, true]) {
    testWidgets('blur off: no filter at any point of the motion: highContrast=$highContrast', (tester) async {
      final theme = buildLightTheme();
      await _open(
        tester,
        (_) => const SizedBox(height: 240, child: Text('内容')),
        highContrast: highContrast,
        theme: highContrast
            ? theme
            : theme.copyWith(extensions: [theme.extension<DshSurfaces>()!.copyWith(blurEnabled: false)]),
      );
      void expectFallback(String reason) {
        expect(_sheetBlur, findsNothing, reason: reason);
        expect(_fill(tester), _sheetStyle(tester).fallbackFill, reason: reason);
      }

      expectFallback('the frame the sheet appears in');
      await tester.pump(const Duration(milliseconds: 60));
      expectFallback('mid-rise');
      await tester.pumpAndSettle();
      expectFallback('at rest');
      final finger = await tester.startGesture(tester.getCenter(find.text('内容')));
      await finger.moveBy(const Offset(0, 30));
      await tester.pump();
      expectFallback('under a drag');
      await finger.up();
      await tester.pumpAndSettle();
      expect(tester.binding.hasScheduledFrame, isFalse, reason: 'no fade is queued while the blur is off');
    });
  }
}
