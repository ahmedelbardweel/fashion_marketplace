import 'package:fashion_marketplace/core/widgets/app_skeleton.dart';
import 'package:fashion_marketplace/core/widgets/product_grid_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('a reused card displays the new product image', (tester) async {
    Widget card(String url) => MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 180,
          height: 300,
          child: ProductGridCard(meta: '99', imageUrl: url),
        ),
      ),
    );
    await tester.pumpWidget(card('https://example.invalid/first.png'));
    await tester.pumpWidget(card('https://example.invalid/second.png'));
    final images = tester.widgetList<AppNetworkImage>(
      find.byType(AppNetworkImage),
    );
    expect(images, isNotEmpty);
    expect(
      images.map((image) => image.url),
      everyElement(endsWith('/second.png')),
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('changing favorites does not rebuild the product images', (
    tester,
  ) async {
    Widget grid(int selected) => MaterialApp(
      home: Scaffold(
        body: GridView.builder(
          gridDelegate: const ProductGridDelegate(),
          itemCount: 8,
          itemBuilder: (_, i) => ProductGridCard(
            meta: '99',
            imageUrl: 'https://example.invalid/$i.png',
            isFavorite: i == selected,
            onToggleFavorite: () async {},
          ),
        ),
      ),
    );
    await tester.pumpWidget(grid(-1));
    await tester.pump();
    final previous = debugOnRebuildDirtyWidget;
    var builds = 0;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      if (element.widget is AppNetworkImage) builds++;
    };
    try {
      for (var i = 0; i < 8; i++) {
        await tester.pumpWidget(grid(i));
      }
    } finally {
      debugOnRebuildDirtyWidget = previous;
    }
    debugPrint('Image rebuilds after eight changes: $builds');
    expect(find.byType(AppNetworkImage), findsNWidgets(8));
    expect(builds, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
