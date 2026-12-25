import 'package:flutter/material.dart';
import 'package:flutter_hbb/linkdesk/toolbar_dock_motion.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('dockAlignmentForEdge', () {
    test('maps fraction [0..1] symmetrically onto all four edges', () {
      expect(dockAlignmentForEdge(LinkDeskDockEdge.top, 0.0), Alignment.topLeft);
      expect(
          dockAlignmentForEdge(LinkDeskDockEdge.top, 0.5), Alignment.topCenter);
      expect(
          dockAlignmentForEdge(LinkDeskDockEdge.top, 1.0), Alignment.topRight);

      expect(dockAlignmentForEdge(LinkDeskDockEdge.bottom, 0.0),
          Alignment.bottomLeft);
      expect(dockAlignmentForEdge(LinkDeskDockEdge.bottom, 1.0),
          Alignment.bottomRight);

      expect(
          dockAlignmentForEdge(LinkDeskDockEdge.left, 0.0), Alignment.topLeft);
      expect(dockAlignmentForEdge(LinkDeskDockEdge.left, 1.0),
          Alignment.bottomLeft);

      expect(dockAlignmentForEdge(LinkDeskDockEdge.right, 0.0),
          Alignment.topRight);
      expect(dockAlignmentForEdge(LinkDeskDockEdge.right, 1.0),
          Alignment.bottomRight);
    });
  });

  group('LinkDeskAnimatedToolbarDock Apple Genie morph motion', () {
    testWidgets('animates smoothly between expanded pill and collapsed notch',
        (tester) async {
      bool collapsed = false;
      int settledCount = 0;
      late StateSetter setHostState;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                setHostState = setState;
                return Align(
                  alignment: Alignment.topCenter,
                  child: LinkDeskAnimatedToolbarDock(
                    collapsed: collapsed,
                    edge: LinkDeskDockEdge.top,
                    fraction: 0.5,
                    onAnimationSettled: () => settledCount++,
                    expandedChild: const SizedBox(
                      key: Key('expanded_pill'),
                      width: 420,
                      height: 36,
                    ),
                    collapsedChild: const SizedBox(
                      key: Key('collapsed_notch'),
                      width: 62,
                      height: 14,
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      );

      // Initially settled expanded: expanded pill visible, collapsed notch offstage.
      expect(find.byKey(const Key('expanded_pill')), findsOneWidget);
      expect(find.byKey(const Key('collapsed_notch')), findsNothing);
      final expandedDockSize =
          tester.getSize(find.byType(LinkDeskAnimatedToolbarDock));
      expect(expandedDockSize.width, equals(420.0));

      // Trigger smooth collapse -> mid-flight both layers animate together.
      setHostState(() => collapsed = true);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 180));
      expect(find.byKey(const Key('expanded_pill')), findsOneWidget);
      expect(find.byKey(const Key('collapsed_notch')), findsOneWidget);

      // Settle collapse -> expanded pill offstage, collapsed notch owns exact bounds.
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('expanded_pill')), findsNothing);
      expect(find.byKey(const Key('collapsed_notch')), findsOneWidget);
      final collapsedDockSize =
          tester.getSize(find.byType(LinkDeskAnimatedToolbarDock));
      expect(collapsedDockSize.width, equals(62.0));
      expect(collapsedDockSize.height, equals(14.0));
      expect(settledCount, equals(1));

      // Trigger expand and interrupt mid-flight back to collapse cleanly.
      setHostState(() => collapsed = false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.byKey(const Key('expanded_pill')), findsOneWidget);

      setHostState(() => collapsed = true);
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('expanded_pill')), findsNothing);
      expect(find.byKey(const Key('collapsed_notch')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    for (final testCase in const [
      (edge: LinkDeskDockEdge.top, fraction: 0.0, label: 'top far-left'),
      (edge: LinkDeskDockEdge.top, fraction: 0.25, label: 'top quarter-left'),
      (edge: LinkDeskDockEdge.top, fraction: 0.5, label: 'top center'),
      (edge: LinkDeskDockEdge.top, fraction: 1.0, label: 'top far-right'),
      (edge: LinkDeskDockEdge.bottom, fraction: 0.0, label: 'bottom far-left'),
      (edge: LinkDeskDockEdge.bottom, fraction: 1.0, label: 'bottom far-right'),
      (edge: LinkDeskDockEdge.left, fraction: 0.0, label: 'left top'),
      (edge: LinkDeskDockEdge.left, fraction: 1.0, label: 'left bottom'),
      (edge: LinkDeskDockEdge.right, fraction: 0.0, label: 'right top'),
      (edge: LinkDeskDockEdge.right, fraction: 1.0, label: 'right bottom'),
    ]) {
      testWidgets(
          'collapsed notch stays pixel-locked with 0px jump at ${testCase.label}',
          (tester) async {
        bool collapsed = false;
        late StateSetter setHostState;
        final isHorizontal = testCase.edge == LinkDeskDockEdge.top ||
            testCase.edge == LinkDeskDockEdge.bottom;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 800,
                height: 600,
                child: StatefulBuilder(
                  builder: (_, setState) {
                    setHostState = setState;
                    return Align(
                      alignment: dockAlignmentForEdge(
                        testCase.edge,
                        testCase.fraction,
                      ),
                      child: LinkDeskAnimatedToolbarDock(
                        collapsed: collapsed,
                        edge: testCase.edge,
                        fraction: testCase.fraction,
                        expandedChild: SizedBox(
                          key: const Key('exp'),
                          width: isHorizontal ? 420 : 40,
                          height: isHorizontal ? 36 : 260,
                        ),
                        collapsedChild: SizedBox(
                          key: const Key('col'),
                          width: isHorizontal ? 62 : 14,
                          height: isHorizontal ? 14 : 62,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        );

        // Begin collapse and measure the collapsed notch's layout box right
        // before t == 1.0 (while expanded pill is still in layout).
        setHostState(() => collapsed = true);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 285));
        final midNotchRect = tester.getRect(find.byKey(const Key('col')));

        // Settle at t == 1.0 (expanded pill now Offstage, Stack shrunk to notch).
        await tester.pumpAndSettle();
        final settledNotchRect = tester.getRect(find.byKey(const Key('col')));

        // Must be strictly anchored with zero jump along the edge!
        if (isHorizontal) {
          expect(
            (midNotchRect.left - settledNotchRect.left).abs(),
            lessThan(1.5),
            reason:
                'Horizontal snap detected at ${testCase.label}: mid=$midNotchRect settled=$settledNotchRect',
          );
          expect(
            (midNotchRect.right - settledNotchRect.right).abs(),
            lessThan(1.5),
          );
        } else {
          expect(
            (midNotchRect.top - settledNotchRect.top).abs(),
            lessThan(1.5),
            reason:
                'Vertical snap detected at ${testCase.label}: mid=$midNotchRect settled=$settledNotchRect',
          );
          expect(
            (midNotchRect.bottom - settledNotchRect.bottom).abs(),
            lessThan(1.5),
          );
        }
        expect(tester.takeException(), isNull);
      });
    }
  });
}
