import 'package:fashion_marketplace/core/sharing/deep_link_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('DeepLinkService.extractProductId', () {
    test('parses custom inshow:// product schemes', () {
      expect(
        DeepLinkService.extractProductId(Uri.parse('inshow://product/abc-123')),
        'abc-123',
      );
      expect(
        DeepLinkService.extractProductId(Uri.parse('inshow://p/xyz-999')),
        'xyz-999',
      );
      expect(
        DeepLinkService.extractProductId(
          Uri.parse('inshow://product?id=query-42'),
        ),
        'query-42',
      );
    });

    test('parses Supabase Edge Function and HTTPS web share links', () {
      expect(
        DeepLinkService.extractProductId(
          Uri.parse(
            'https://demo.supabase.co/functions/v1/product-share?id=prod-77&lang=en',
          ),
        ),
        'prod-77',
      );
      expect(
        DeepLinkService.extractProductId(
          Uri.parse('https://inshow.vercel.app/p/prod-88'),
        ),
        'prod-88',
      );
      expect(
        DeepLinkService.extractProductId(
          Uri.parse('https://inshow.app/products/prod-99'),
        ),
        'prod-99',
      );
    });

    test('ignores Supabase OAuth callbacks and unrelated URLs', () {
      expect(
        DeepLinkService.extractProductId(
          Uri.parse('io.supabase.shopy://login-callback/?code=123'),
        ),
        isNull,
      );
      expect(
        DeepLinkService.extractProductId(Uri.parse('https://example.com/about')),
        isNull,
      );
    });
  });
}
