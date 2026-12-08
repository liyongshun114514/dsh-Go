// The glass of a panel that slides in and out: **glass from the first frame**. The rise, the
// fall and a drag all blur what is behind them over the glass fill; nothing is ever opaque and
// nothing waits for the panel to stop. Blur stays off only where accessibility asks for it.
//
//   flutter test test/theme/sliding_glass_test.dart

import 'package:dsh_app/ui/theme/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

class _Motion extends AnimationController {
  _Motion({required super.vsync, super.value});

  final _clients = <VoidCallback>[];

  bool get hasClients => _clients.isNotEmpty;

  @override
  void addListener(VoidCallback listener) {
    _clients.add(listener);
    super.addListener(listener);
  }

  @override
  void removeListener(VoidCallback listener) {
    _clients.remove(listener);
    super.removeListener(listener);
  }
}

class _Counts {
  var inits = 0;
  var builds = 0;
  var disposes = 0;
}

class _Counted extends StatefulWidget {
  const _Counted(this.counts);

  final _Counts counts;

  @override
  State<_Counted> createState() => _CountedState();
}

class _CountedState extends State<_Counted> {
  @override
  void initState() {
    super.initState();
    widget.counts.inits++;
  }

  @override
  Widget build(BuildContext context) {
    widget.counts.builds++;
    return const SizedBox(width: 240, height: 320, child: Text('Panel content'));
  }

  @override
  void dispose() {
    widget.counts.disposes++;
    super.dispose();
  }
}

Future<void> _mount(
  WidgetTester tester,
  Animation<double> motion, {
  Widget child = const SizedBox(width: 240, height: 320),
  ThemeData? theme,
  bool reduced = false,
  bool highContrast = false,
  Animation<double>? held,
}) => tester.pumpWidget(
  MaterialApp(
    theme: theme ?? buildLightTheme(),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: reduced, highContrast: highContrast),
      child: child!,
    ),
    home: Scaffold(
      body: Center(
        child: SlidingGlass(
          motion: motion,
          held: held,
          tier: GlassTier.sheet,
          borderRadius: const BorderRadius.all(Radius.circular(28)),
          child: child,
        ),
      ),
    ),
  ),
);

RenderBackdropFilter _filter(WidgetTester tester) => tester.renderObject(find.byType(BackdropFilter));

/// The panel never passes [GlassSurface.settled]: it is always glass.
double? _settled(WidgetTester tester) => tester.widget<GlassSurface>(find.byType(GlassSurface)).settled;

Color _fill(WidgetTester tester) {
  final box = find.descendant(of: find.byType(GlassSurface), matching: find.byType(DecoratedBox)).first;
  return (tester.widget<DecoratedBox>(box).decoration as ShapeDecoration).color!;
}

/// Blur on, glass fill, nothing queued: what every frame of a moving panel must look like.
void _expectGlass(WidgetTester tester, GlassStyle style, {String? reason}) {
  expect(_filter(tester).enabled, isTrue, reason: reason);
  expect(_fill(tester), style.fill, reason: reason);
  expect(_settled(tester), isNull, reason: reason ?? 'no opaque phase and no fade to wait for');
}

void main() {
  for (final theme in [buildLightTheme(), buildDarkTheme()]) {
    testWidgets('glass from the first frame, and on every frame of the close: ${theme.brightness}', (
      tester,
    ) async {
      final motion = _Motion(vsync: tester, value: 1);
      addTearDown(motion.dispose);
      final counts = _Counts();
      await _mount(tester, motion, theme: theme, child: _Counted(counts));
      final filter = _filter(tester);
      final style = theme.extension<DshSurfaces>()!.sheet;
      final builds = counts.builds;
      _expectGlass(tester, style, reason: 'at rest');

      motion.value = 0.99;
      await tester.pump();
      expect(_filter(tester), same(filter), reason: 'the blur layer stays in the tree');
      _expectGlass(tester, style, reason: 'the first moving frame blurs like the rest');
      await tester.pump(const Duration(milliseconds: 60));
      _expectGlass(tester, style, reason: 'mid-fall');
      await tester.pumpAndSettle();
      _expectGlass(tester, style, reason: 'out of sight');
      expect(_filter(tester), same(filter));
      expect(counts.inits, 1);
      expect(counts.builds, builds);
      expect(counts.disposes, 0);
      await tester.pumpWidget(const SizedBox());
      expect(counts.disposes, 1);
      expect(motion.hasClients, isFalse, reason: 'the glass does not listen to the motion');
    });
  }

  testWidgets('opening blurs on the very first frame and never turns opaque', (tester) async {
    final motion = _Motion(vsync: tester, value: 0);
    addTearDown(motion.dispose);
    final theme = buildLightTheme();
    await _mount(tester, motion, theme: theme);
    final filter = _filter(tester);
    final style = theme.extension<DshSurfaces>()!.sheet;
    _expectGlass(tester, style, reason: 'frame 0, before anything moved');
    for (final value in [0.2, 0.6, 0.95]) {
      motion.value = value;
      await tester.pump(const Duration(milliseconds: 60));
      _expectGlass(tester, style, reason: 'at $value on the way up');
    }
    motion.value = 1;
    await tester.pump();
    _expectGlass(tester, style, reason: 'landing does not fade anything in');
    await tester.pumpAndSettle();
    _expectGlass(tester, style, reason: 'at rest');
    expect(_filter(tester), same(filter));
    expect(tester.binding.hasScheduledFrame, isFalse, reason: 'no settle animation is left to run');
  });

  testWidgets('a drag keeps the blur and the glass fill, then so does the way out', (tester) async {
    final motion = _Motion(vsync: tester, value: 0);
    // Unbounded: a drag offset goes past the motion's 0..1.
    final held = AnimationController.unbounded(vsync: tester);
    addTearDown(motion.dispose);
    addTearDown(held.dispose);
    final theme = buildLightTheme();
    await _mount(tester, motion, theme: theme, held: held);
    final filter = _filter(tester);
    final style = theme.extension<DshSurfaces>()!.sheet;
    _expectGlass(tester, style, reason: 'before the rise');

    motion.value = 1;
    await tester.pump();
    _expectGlass(tester, style, reason: 'at rest');

    held.value = 30;
    await tester.pump();
    _expectGlass(tester, style, reason: 'held under a finger');
    held.value = 12;
    await tester.pump(const Duration(milliseconds: 40));
    _expectGlass(tester, style, reason: 'still held');
    held.value = 0;
    await tester.pump();
    _expectGlass(tester, style, reason: 'let go');

    motion.value = 0.8;
    await tester.pump();
    _expectGlass(tester, style, reason: 'dragged back down');
    motion.value = 0;
    await tester.pump();
    _expectGlass(tester, style, reason: 'out of sight');
    expect(_filter(tester), same(filter), reason: 'one blur layer throughout');
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('replacing the motion does not rebuild the panel or change its glass', (tester) async {
    final old = _Motion(vsync: tester, value: 1);
    final next = _Motion(vsync: tester, value: 0.5);
    addTearDown(old.dispose);
    addTearDown(next.dispose);
    final theme = buildLightTheme();
    final counts = _Counts();
    await _mount(tester, old, theme: theme, child: _Counted(counts));
    final filter = _filter(tester);
    final style = theme.extension<DshSurfaces>()!.sheet;
    final builds = counts.builds;
    await _mount(tester, next, theme: theme, child: _Counted(counts));
    expect(old.hasClients, isFalse);
    expect(next.hasClients, isFalse);
    expect(_filter(tester), same(filter));
    _expectGlass(tester, style);
    old.value = 0;
    await tester.pump();
    _expectGlass(tester, style, reason: 'the old motion no longer reaches it');
    next.value = 1;
    await tester.pumpAndSettle();
    _expectGlass(tester, style);
    expect(counts.inits, 1, reason: 'the same element carries on');
    expect(counts.builds, builds + 1, reason: 'the swapped panel builds once, not per frame');
    await tester.pumpWidget(const SizedBox());
    expect(counts.disposes, 1);
    next.value = 0;
    expect(tester.takeException(), isNull);
  });

  testWidgets('reduced motion still shows glass, with nothing to animate', (tester) async {
    final motion = _Motion(vsync: tester, value: 1);
    addTearDown(motion.dispose);
    final theme = buildLightTheme();
    await _mount(tester, motion, theme: theme, reduced: true);
    final style = theme.extension<DshSurfaces>()!.sheet;
    _expectGlass(tester, style, reason: 'at rest');
    motion.value = 0.5;
    await tester.pump();
    _expectGlass(tester, style, reason: 'mid-move');
    motion.value = 1;
    await tester.pump();
    _expectGlass(tester, style, reason: 'back at rest');
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  for (final highContrast in [false, true]) {
    testWidgets('blur off creates no filter at any point of the motion: highContrast=$highContrast', (
      tester,
    ) async {
      final motion = _Motion(vsync: tester, value: 1);
      addTearDown(motion.dispose);
      final theme = buildLightTheme();
      await _mount(
        tester,
        motion,
        highContrast: highContrast,
        theme: highContrast
            ? theme
            : theme.copyWith(extensions: [theme.extension<DshSurfaces>()!.copyWith(blurEnabled: false)]),
      );
      final style = theme.extension<DshSurfaces>()!.sheet;
      void expectFallback(String reason) {
        expect(find.byType(BackdropFilter), findsNothing, reason: reason);
        expect(_fill(tester), style.fallbackFill, reason: reason);
        expect(_settled(tester), isNull);
      }

      expectFallback('at rest');
      for (final value in <double>[0.6, 0, 0.4, 1]) {
        motion.value = value;
        await tester.pump(const Duration(milliseconds: 40));
        expectFallback('at $value');
      }
      // Coming back to rest with the blur off must not queue a fade either.
      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isFalse);
    });
  }

  testWidgets('a permanently open panel is glass with nothing scheduled', (tester) async {
    final theme = buildLightTheme();
    await _mount(tester, const AlwaysStoppedAnimation(1), theme: theme);
    await tester.pumpAndSettle();
    _expectGlass(tester, theme.extension<DshSurfaces>()!.sheet);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('GlassSurface still honours settled: 0 for glass over a native view', (tester) async {
    final theme = buildLightTheme();
    final style = theme.extension<DshSurfaces>()!.sheet;
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: const Scaffold(
          body: Center(
            child: GlassSurface(
              tier: GlassTier.sheet,
              settled: 0,
              borderRadius: BorderRadius.all(Radius.circular(28)),
              child: SizedBox(width: 240, height: 320),
            ),
          ),
        ),
      ),
    );
    expect(_filter(tester).enabled, isFalse, reason: 'nothing to sample behind a native view');
    expect(_fill(tester), style.fallbackFill);
  });
}
