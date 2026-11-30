import 'dart:typed_data';

import 'package:fashion_marketplace/core/utils/app_image_compressor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  test(
    'catalog derivative is bounded at 420px while the original stays intact',
    () async {
      final original = img.Image(width: 1200, height: 800);
      img.fill(original, color: img.ColorRgb8(30, 80, 140));
      final bytes = Uint8List.fromList(img.encodeJpg(original));
      final result = await AppImageCompressor.compressForUpload(
        bytes: bytes,
        fileName: 'product.jpg',
        contentType: 'image/jpeg',
        preset: ImageCompressPreset.thumbnail,
      );
      final thumbnail = img.decodeImage(result.bytes)!;
      expect(thumbnail.width, 420);
      expect(thumbnail.height, 280);
      expect(img.decodeImage(bytes)!.width, 1200);
      expect(result.bytes.length, lessThan(bytes.length));
    },
  );

  test('transparent catalog derivative retains transparency', () async {
    final original = img.Image(width: 800, height: 1000, numChannels: 4);
    img.fillRect(
      original,
      x1: 200,
      y1: 200,
      x2: 600,
      y2: 800,
      color: img.ColorRgba8(100, 40, 20, 255),
    );
    final result = await AppImageCompressor.compressForUpload(
      bytes: Uint8List.fromList(img.encodePng(original)),
      fileName: 'cutout.png',
      contentType: 'image/png',
      preset: ImageCompressPreset.thumbnail,
    );
    final thumbnail = img.decodeImage(result.bytes)!;
    expect(thumbnail.height, 420);
    expect(thumbnail.getPixel(0, 0).a, 0);
    expect(result.contentType, 'image/png');
  });
}
