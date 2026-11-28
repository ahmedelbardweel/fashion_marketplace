import 'dart:async';

import 'package:fashion_marketplace/core/network/tryon_bandwidth_guard.dart';
import 'package:fashion_marketplace/core/services/vidu_tryon_service.dart';
import 'package:fashion_marketplace/core/services/decart_vton_sdk_service.dart';
import 'package:fashion_marketplace/features/virtual_tryon/data/decart_session_config.dart';
import 'package:fashion_marketplace/core/utils/app_image_compressor.dart';
import 'package:fashion_marketplace/features/virtual_tryon/domain/tryon_session.dart';
import 'package:fashion_marketplace/features/virtual_tryon/presentation/tryon_performance_monitor.dart';
import 'package:fashion_marketplace/features/virtual_tryon/presentation/tryon_video_viewport.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _rtc = MethodChannel('fashion/vidu_rtc/methods');
const _garment = GarmentSelection(
  id: 'shirt',
  name: 'Shirt',
  imageUrl: 'https://example.com/shirt.jpg',
);

SupabaseClient _client() =>
    SupabaseClient('https://example.com', 'test-public-key');

class _LiveWithoutFrame extends ViduLiveService {
  _LiveWithoutFrame() : super(client: _client(), isPlatformSupported: false);
  @override
  Future<ViduLiveSessionData> startSession({
    required String garmentImageUrl,
    required TryonBandwidthMode bandwidthMode,
  }) async {
    status.value = ViduLiveStatus.live;
    return const ViduLiveSessionData(
      liveId: 'id',
      clientSecret: 'temporary',
      renderUid: 'render',
      rtcToken: 'temporary',
      rtcChannelId: 'channel',
      rtcUserId: 'user',
      sessionDurationSeconds: 30,
      dailyLimit: 3,
      usedToday: 1,
      remainingToday: 2,
    );
  }
}

class _Surface extends StatefulWidget {
  const _Surface(this.onCreate, this.onDispose);
  final VoidCallback onCreate, onDispose;
  @override
  State<_Surface> createState() => _SurfaceState();
}

class _SurfaceState extends State<_Surface> {
  @override
  void initState() {
    super.initState();
    widget.onCreate();
  }

  @override
  void dispose() {
    widget.onDispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const ColoredBox(color: Colors.black);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final calls = <String>[];
  setUp(() {
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_rtc, (call) async {
          calls.add(call.method);
          return true;
        });
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_rtc, null);
  });

  test(
    'Decart rejects an oversized chunked download before buffering it all',
    () async {
      var received = 0;
      var cancelled = false;
      Stream<List<int>> chunks() async* {
        try {
          for (var i = 0; i < 12; i++) {
            received++;
            yield Uint8List(1024 * 1024);
          }
        } finally {
          cancelled = true;
        }
      }

      final client = MockClient.streaming(
        (_, _) async => http.StreamedResponse(chunks(), 200),
      );
      final service = DecartVtonSdkService(
        isPlatformSupported: true,
        ensureCameraPermission: () async => true,
        httpClient: client,
        loadConfig: () async => DecartSessionConfig(
          clientToken: 'unused',
          model: 'lucy-vton-latest',
        ),
      );
      await expectLater(service.start(_garment), throwsA(isA<TryonFailure>()));
      expect(received, 6);
      expect(cancelled, isTrue);
      await service.dispose();
      client.close();
    },
  );

  test(
    'Decart prewarm requests for one reference share one download',
    () async {
      var requests = 0;
      final requested = Completer<void>();
      final response = Completer<http.StreamedResponse>();
      final client = MockClient.streaming((_, _) {
        requests++;
        if (!requested.isCompleted) requested.complete();
        return response.future;
      });
      final service = DecartVtonSdkService(
        httpClient: client,
        loadConfig: () async => DecartSessionConfig(
          clientToken: 'unused',
          model: 'lucy-vton-latest',
        ),
      );
      final one = service.prewarmGarmentImage(_garment.imageUrl);
      final two = service.prewarmGarmentImage(_garment.imageUrl);
      await requested.future;
      response.complete(
        http.StreamedResponse(
          Stream.value(img.encodePng(img.Image(width: 2, height: 2))),
          200,
        ),
      );
      await Future.wait([one, two]);
      expect(requests, 1);
      await service.dispose();
      client.close();
    },
  );

  test(
    'disposing an idle Vidu service cannot close another room camera',
    () async {
      final idle = ViduLiveService(
        client: _client(),
        isPlatformSupported: true,
      );
      final created = Completer<Map<String, dynamic>>();
      final requested = Completer<void>();
      final active = ViduLiveService(
        client: _client(),
        isPlatformSupported: true,
        ensureOnline: () async {},
        ensureCameraPermission: () async => true,
        createSession: (_) {
          requested.complete();
          return created.future;
        },
      );
      final pending = expectLater(
        active.startSession(
          garmentImageUrl: _garment.imageUrl,
          bandwidthMode: TryonBandwidthMode.dataSaver,
        ),
        throwsA(isA<ViduTryonException>()),
      );
      await requested.future;
      await idle.dispose();
      expect(calls, ['startPreview']);
      await active.stopSession();
      created.complete({});
      await pending;
      expect(calls, ['startPreview', 'leave']);
      await active.dispose();
    },
  );

  test(
    'leaving during permission never starts Vidu preview or requests a session',
    () async {
      final permission = Completer<bool>();
      final requested = Completer<void>();
      var created = 0;
      final service = ViduLiveService(
        client: _client(),
        isPlatformSupported: true,
        ensureOnline: () async {},
        ensureCameraPermission: () {
          requested.complete();
          return permission.future;
        },
        createSession: (_) async {
          created++;
          return {};
        },
      );
      final result = expectLater(
        service.startSession(
          garmentImageUrl: _garment.imageUrl,
          bandwidthMode: TryonBandwidthMode.dataSaver,
        ),
        throwsA(
          isA<ViduTryonException>().having((e) => e.code, 'code', 'cancelled'),
        ),
      );
      await requested.future;
      await service.stopSession();
      permission.complete(true);
      await result;
      expect(calls, isNot(contains('startPreview')));
      expect(created, 0);
      await service.dispose();
    },
  );

  test(
    'a late server session is ended after navigation instead of opening RTC',
    () async {
      final response = Completer<Map<String, dynamic>>();
      final requested = Completer<void>();
      final ended = <String>[];
      final service = ViduLiveService(
        client: _client(),
        isPlatformSupported: true,
        ensureOnline: () async {},
        ensureCameraPermission: () async => true,
        createSession: (_) {
          requested.complete();
          return response.future;
        },
        endSession: (id, failed) async {
          ended.add('$id:$failed');
        },
      );
      final result = expectLater(
        service.startSession(
          garmentImageUrl: _garment.imageUrl,
          bandwidthMode: TryonBandwidthMode.dataSaver,
        ),
        throwsA(isA<ViduTryonException>()),
      );
      await requested.future;
      expect(calls, contains('startPreview'));
      await service.stopSession();
      response.complete({'liveId': 'late-session'});
      await result;
      expect(calls, isNot(contains('join')));
      expect(ended, ['late-session:true']);
      expect(calls.last, 'leave');
      await service.dispose();
    },
  );

  test(
    'failed Vidu setup releases the camera and concurrent stops share cleanup',
    () async {
      final service = ViduLiveService(
        client: _client(),
        isPlatformSupported: true,
        ensureOnline: () async {},
        ensureCameraPermission: () async => true,
        createSession: (_) async => throw const ViduTryonException('failed'),
      );
      await expectLater(
        service.startSession(
          garmentImageUrl: _garment.imageUrl,
          bandwidthMode: TryonBandwidthMode.dataSaver,
        ),
        throwsA(isA<ViduTryonException>()),
      );
      expect(calls, ['startPreview', 'leave']);
      final one = service.stopSession();
      final two = service.stopSession();
      expect(identical(one, two), isTrue);
      await Future.wait([one, two]);
      await Future.wait([service.dispose(), service.dispose()]);
    },
  );

  test(
    'Vidu does not declare connected before a rendered remote frame',
    () async {
      final live = _LiveWithoutFrame();
      final session = ViduLiveTryonSession(liveService: live);
      final states = <DecartSessionStatus>[];
      final sub = session.events.listen((event) => states.add(event.status));
      await session.start(_garment);
      await Future<void>.delayed(Duration.zero);
      expect(states, isNot(contains(DecartSessionStatus.connected)));
      live.hasRemoteFrame.value = true;
      await Future<void>.delayed(Duration.zero);
      expect(states.last, DecartSessionStatus.connected);
      await sub.cancel();
      await session.dispose();
    },
  );

  test(
    'OS pressure downgrades without toggling back on subsequent samples',
    () async {
      final focus = TryonNetworkFocus.instance;
      await focus.autoDetectBandwidthMode(resetManualOverride: true);
      focus.setManualBandwidthMode(TryonBandwidthMode.highQuality);
      var critical = 0;
      var snapshot = <Object?, Object?>{'constrained': true};
      final monitor = TryonPerformanceMonitor(
        onConstrained: focus.constrainForDevicePressure,
        onCritical: () => critical++,
        readBudget: () async => snapshot,
      );
      await monitor.sample();
      focus.setManualBandwidthMode(TryonBandwidthMode.highQuality);
      expect(focus.bandwidthMode.value, TryonBandwidthMode.dataSaver);
      snapshot = {'critical': true};
      await monitor.sample();
      expect(critical, 1);
      monitor.stop();
      await focus.autoDetectBandwidthMode(resetManualOverride: true);
    },
  );

  test(
    'stopped pressure monitor ignores an outstanding platform reply',
    () async {
      final reply = Completer<Map<Object?, Object?>?>();
      var callbacks = 0;
      final monitor = TryonPerformanceMonitor(
        onConstrained: () => callbacks++,
        onCritical: () => callbacks++,
        readBudget: () => reply.future,
      );
      final pending = monitor.sample();
      monitor.stop();
      reply.complete({'critical': true});
      await pending;
      expect(callbacks, 0);
    },
  );

  testWidgets('zoom across 1x preserves the existing video surface', (
    tester,
  ) async {
    var created = 0, disposed = 0;
    final zoom = ValueNotifier<double>(1);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: TryonVideoViewport(
          zoom: zoom,
          isPinching: () => true,
          child: _Surface(() => created++, () => disposed++),
        ),
      ),
    );
    for (final value in [.5, 1.5, 1.0, 2.0, 1.0]) {
      zoom.value = value;
      await tester.pump();
    }
    expect(created, 1);
    expect(disposed, 0);
    await tester.pumpWidget(const SizedBox());
    expect(disposed, 1);
    zoom.dispose();
  });

  test(
    'try-on rejects a tiny encoded file advertising excessive decoded pixels',
    () async {
      // PNG dimensions can describe huge decoded buffers despite few input bytes.
      final png = Uint8List.fromList(
        img.encodePng(img.Image(width: 1, height: 1)),
      );
      final header = ByteData.sublistView(png);
      header.setUint32(16, 4096);
      header.setUint32(20, 4096);
      var crc = 0xffffffff;
      for (final byte in png.sublist(12, 29)) {
        crc ^= byte;
        for (var bit = 0; bit < 8; bit++) {
          crc = (crc & 1) != 0 ? (crc >> 1) ^ 0xedb88320 : crc >> 1;
        }
      }
      header.setUint32(29, crc ^ 0xffffffff);
      await expectLater(
        AppImageCompressor.compressBytes(
          png,
          preset: ImageCompressPreset.tryonGarment,
        ),
        throwsA(isA<FormatException>()),
      );
    },
  );
}
