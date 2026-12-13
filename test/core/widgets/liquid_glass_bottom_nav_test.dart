import 'package:fashion_marketplace/core/theme/app_design.dart';
import 'package:fashion_marketplace/core/widgets/liquid_glass_bottom_nav.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

void main() {
  Widget wrapNav({
    required int currentIndex,
    required ValueChanged<int> onSelect,
    TextDirection direction = TextDirection.rtl,
    int badge = 0,
  }) {
    return LiquidGlassWidgets.wrap(
      brightnessResolver: Theme.maybeBrightnessOf,
      child: MaterialApp(
        home: Directionality(
          textDirection: direction,
          child: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: LiquidGlassBottomNav(
                currentIndex: currentIndex,
                items: [
                  LiquidGlassNavItem(
                    label: 'الرئيسية',
                    icon: AppIcons.home,
                    activeIcon: AppIcons.homeActive,
                    onTap: () => onSelect(0),
                  ),
                  LiquidGlassNavItem(
                    label: 'المنتجات',
                    icon: AppIcons.grid,
                    activeIcon: AppIcons.gridActive,
                    badgeCount: badge,
                    onTap: () => onSelect(1),
                  ),
                  LiquidGlassNavItem(
                    label: 'حسابي',
                    icon: AppIcons.user,
                    activeIcon: AppIcons.userActive,
                    onTap: () => onSelect(2),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('taps switch tabs and render badges cleanly', (tester) async {
    var selected = 0;
    await tester.pumpWidget(
      StatefulBuilder(
        builder: (context, setState) => wrapNav(
          currentIndex: selected,
          badge: 7,
          onSelect: (i) => setState(() => selected = i),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('7'), findsAtLeastNWidgets(1));

    await tester.tap(find.text('المنتجات').first);
    await tester.pumpAndSettle();
    expect(selected, 1);

    await tester.tap(find.text('حسابي').first);
    await tester.pumpAndSettle();
    expect(selected, 2);
  });

  testWidgets('horizontal scrubbing navigates in RTL direction', (tester) async {
    var selected = 0;
    await tester.pumpWidget(
      StatefulBuilder(
        builder: (context, setState) => wrapNav(
          currentIndex: selected,
          direction: TextDirection.rtl,
          onSelect: (i) => setState(() => selected = i),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Detached Liquid Glass AI Assistant circle renders beside the tab pill.
    expect(find.byIcon(AppIcons.voiceAi), findsOneWidget);

    // In RTL, index 0 is rightmost inside the tab pill and index 2 is leftmost
    // inside the tab pill (just to the right of the detached assistant circle).
    final firstTabCenter = tester.getCenter(find.text('الرئيسية').first);
    final lastTabCenter = tester.getCenter(find.text('حسابي').first);

    await tester.dragFrom(firstTabCenter, lastTabCenter - firstTabCenter);
    await tester.pumpAndSettle();

    expect(selected, 2);
  });
}
