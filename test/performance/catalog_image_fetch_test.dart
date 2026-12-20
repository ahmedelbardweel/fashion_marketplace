import 'dart:io';

import 'package:fashion_marketplace/core/offline/offline_image_cache_service.dart';
import 'package:fashion_marketplace/core/widgets/product_spotlight_stage.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class _CacheDirectory extends PathProviderPlatform {
  _CacheDirectory(this.path);
  final String path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('cold image display and light analysis share the same download', () async {
    final previous = HttpOverrides.current;
    HttpOverrides.global = null;
    final directory = await Directory.systemTemp.createTemp('catalog_images');
    final previousPaths = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _CacheDirectory(directory.path);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() async {
      await server.close(force: true);
      await directory.delete(recursive: true);
      PathProviderPlatform.instance = previousPaths;
      HttpOverrides.global = previous;
    });
    final image = await rootBundle.load('assets/images/app_logo.png');
    var requests = 0;
    server.listen((request) async {
      requests++;
      await Future<void>.delayed(const Duration(milliseconds: 150));
      request.response.add(
        image.buffer.asUint8List(image.offsetInBytes, image.lengthInBytes),
      );
      await request.response.close();
    });
    final cache = OfflineImageCacheService.instance;
    await cache.initialize();
    for (var i = 0; i < 8; i++) {
      final url = 'http://127.0.0.1:${server.port}/$i.png';
      final file = cache.getOrDownloadFile(url);
      expect(await GarmentLuminanceAnalyzer.measureLuminance(url), isNotNull);
      expect(await file, isNotNull);
    }
    debugPrint(
      'Catalog cold load: $requests requests, ${requests * image.lengthInBytes} response bytes',
    );
    expect(requests, 8);
  });
}
