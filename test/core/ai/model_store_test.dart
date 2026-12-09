import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:fashion_marketplace/core/ai/model_store_native.dart' as store;

void main() {
  late Directory directory;
  final bytes = utf8.encode('GGUF-model-fixture');
  final digest = sha256.convert(bytes).toString();
  const filename = 'Qwen_Qwen3-0.6B-Q4_K_M.gguf';

  setUp(() async {
    directory = await Directory.systemTemp.createTemp(
      'assistant_download_test_',
    );
  });
  tearDown(() async {
    await directory.delete(recursive: true);
  });

  MockClient client({bool corrupt = false, bool resume = false}) =>
      MockClient((request) async {
        if (request.url.path.startsWith('/api/')) {
          return http.Response(
            jsonEncode({
              'sha': 'a' * 40,
              'siblings': [
                {
                  'rfilename': filename,
                  'lfs': {'size': bytes.length, 'sha256': digest},
                },
              ],
            }),
            200,
          );
        }
        expect(request.url.path, contains('/${'a' * 40}/'));
        if (resume) {
          expect(request.headers['Range'], 'bytes=5-');
          return http.Response.bytes(
            bytes.sublist(5),
            206,
            headers: {
              'content-range': 'bytes 5-${bytes.length - 1}/${bytes.length}',
            },
          );
        }
        return http.Response.bytes(
          corrupt ? List.filled(bytes.length, 0) : bytes,
          200,
        );
      });

  test(
    'completed model is accepted, subsequent corruption is rejected',
    () async {
      await store.downloadModel(
        (_, _) {},
        () => false,
        directory: directory,
        httpClient: client(),
      );
      expect(await store.hasModel(directory: directory), isTrue);
      await File(
        '${directory.path}/$filename',
      ).writeAsBytes(List.filled(bytes.length, 0));
      expect(await store.hasModel(directory: directory), isFalse);
    },
  );

  test('resumes a partial file and verifies the complete model', () async {
    await File(
      '${directory.path}/$digest.part',
    ).writeAsBytes(bytes.sublist(0, 5));
    final counts = <int>[];
    await store.downloadModel(
      (count, _) => counts.add(count),
      () => false,
      directory: directory,
      httpClient: client(resume: true),
    );
    expect(counts.first, 5);
    expect(counts.last, bytes.length);
    expect(await store.hasModel(directory: directory), isTrue);
  });

  test('bad checksum never marks a model as downloaded', () async {
    await expectLater(
      store.downloadModel(
        (_, _) {},
        () => false,
        directory: directory,
        httpClient: client(corrupt: true),
      ),
      throwsA(isA<HttpException>()),
    );
    expect(await store.hasModel(directory: directory), isFalse);
    expect(await File('${directory.path}/$digest.part').exists(), isFalse);
  });

  test('cancellation preserves partial bytes without marking ready', () async {
    await File(
      '${directory.path}/$digest.part',
    ).writeAsBytes(bytes.sublist(0, 5));
    await store.downloadModel(
      (_, _) {},
      () => true,
      directory: directory,
      httpClient: client(),
    );
    expect(await File('${directory.path}/$digest.part').length(), 5);
    expect(await store.hasModel(directory: directory), isFalse);
  });
}
