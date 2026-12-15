import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fashion_marketplace/core/ai/model_store_native.dart';

void main() {
  late Directory directory;
  late ModelInstallation model;
  final bytes = utf8.encode('GGUF-model-fixture');
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('assistant_model_');
    model = ModelInstallation(
      directory,
      size: bytes.length,
      digest: sha256.convert(bytes).toString(),
    );
  });
  tearDown(() => directory.delete(recursive: true));

  test(
    'completed background file is verified before reuse after restart',
    () async {
      await model.file.writeAsBytes(bytes);
      expect(await model.ready(), isFalse);
      await model.verify();
      final restored = ModelInstallation(
        directory,
        size: model.size,
        digest: model.digest,
      );
      expect(await restored.ready(), isTrue);
      expect(
        await ModelInstallation(
          directory,
          size: model.size,
          digest: 'different',
        ).ready(),
        isFalse,
      );
    },
  );
  test('truncated or corrupt transfers never become ready', () async {
    for (final invalid in [bytes.sublist(1), List.filled(bytes.length, 0)]) {
      await model.file.writeAsBytes(invalid);
      await expectLater(model.verify(), throwsA(isA<FileSystemException>()));
      expect(await model.ready(), isFalse);
      expect(await model.file.exists(), isFalse);
    }
  });
  test('cannot reuse a stale receipt after replacement', () async {
    await model.file.writeAsBytes(bytes);
    await model.verify();
    await model.file.setLastModified(DateTime(2020));
    expect(await model.ready(), isFalse);
  });
}
