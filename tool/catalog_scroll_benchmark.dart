// Run with flutter run --profile -t tool/catalog_scroll_benchmark.dart on Android.
// Uses only local fixtures and a fresh URL namespace on every launch.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show FrameTiming;

import 'package:fashion_marketplace/core/offline/offline_image_cache_service.dart';
import 'package:fashion_marketplace/core/widgets/product_grid_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await OfflineImageCacheService.instance.initialize();
  final image = await rootBundle.load('assets/images/app_logo.png');
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  var requests = 0;
  final paths = <String>{};
  server.listen((request) async {
    requests++;
    paths.add(request.uri.path);
    await Future<void>.delayed(const Duration(milliseconds: 250));
    request.response.headers.contentType = ContentType('image', 'png');
    request.response.add(
      image.buffer.asUint8List(image.offsetInBytes, image.lengthInBytes),
    );
    await request.response.close();
  });
  final controller = ScrollController();
  final frames = <FrameTiming>[];
  WidgetsBinding.instance.addTimingsCallback(frames.addAll);
  final prefix =
      'http://127.0.0.1:${server.port}/${DateTime.now().microsecondsSinceEpoch}';
  runApp(
    MaterialApp(
      home: Scaffold(
        body: GridView.builder(
          controller: controller,
          gridDelegate: const ProductGridDelegate(),
          itemCount: 48,
          itemBuilder: (_, i) =>
              ProductGridCard(meta: '99', imageUrl: '$prefix/$i.png'),
        ),
      ),
    ),
  );
  await WidgetsBinding.instance.endOfFrame;
  await Future<void>.delayed(const Duration(milliseconds: 750));
  frames.clear();
  await controller.animateTo(
    controller.position.maxScrollExtent,
    duration: const Duration(seconds: 5),
    curve: Curves.linear,
  );
  await controller.animateTo(
    0,
    duration: const Duration(seconds: 5),
    curve: Curves.linear,
  );
  await Future<void>.delayed(const Duration(seconds: 1));
  final build = frames.map((f) => f.buildDuration.inMicroseconds).toList()
    ..sort();
  final raster = frames.map((f) => f.rasterDuration.inMicroseconds).toList()
    ..sort();
  int? p95(List<int> samples) =>
      samples.isEmpty ? null : samples[((samples.length - 1) * .95).round()];
  // Keep one parseable result line in adb logcat, including in profile mode.
  // ignore: avoid_print
  print(
    'CATALOG_BENCH ${jsonEncode({'requests': requests, 'urls': paths.length, 'responseBytes': requests * image.lengthInBytes, 'frames': frames.length, 'buildP95us': p95(build), 'rasterP95us': p95(raster)})}',
  );
  await server.close(force: true);
}
