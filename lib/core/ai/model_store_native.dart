import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

const _repo = 'bartowski/Qwen_Qwen3-0.6B-GGUF';
const _filename = 'Qwen_Qwen3-0.6B-Q4_K_M.gguf';

Future<Directory> _directory() async {
  final root = await getApplicationSupportDirectory();
  return Directory('${root.path}/local_assistant').create(recursive: true);
}

/// Instant (<1ms) check using the verified receipt written after full SHA-256
/// validation during download. Avoids re-hashing 484 MB on every button tap.
Future<bool> hasModelFast({Directory? directory}) async {
  final dir = directory ?? await _directory();
  final file = File('${dir.path}/$_filename');
  final receipt = File('${dir.path}/verified.json');
  if (!await file.exists() || !await receipt.exists()) return false;
  try {
    final metadata = jsonDecode(await receipt.readAsString()) as Map;
    return await file.length() == metadata['size'];
  } catch (_) {
    return false;
  }
}

Future<bool> hasModel({Directory? directory}) async {
  final dir = directory ?? await _directory();
  final file = File('${dir.path}/$_filename');
  final receipt = File('${dir.path}/verified.json');
  if (!await file.exists() || !await receipt.exists()) return false;
  try {
    final metadata = jsonDecode(await receipt.readAsString()) as Map;
    if (await file.length() != metadata['size']) return false;
    final expected = metadata['sha256'];
    final path = file.path;
    final actual = await Isolate.run(
      () async => (await sha256.bind(File(path).openRead()).first).toString(),
    );
    return actual == expected;
  } catch (_) {
    return false;
  }
}

Future<String> verifiedModelPath() async {
  final directory = await _directory();
  if (!await hasModelFast(directory: directory)) {
    throw StateError('The local model is missing or damaged.');
  }
  return '${directory.path}/$_filename';
}

/// Pin each download to the repository revision and verify its LFS SHA-256.
/// Partial bytes survive closing the sheet or restarting the application.
Future<void> downloadModel(
  void Function(int, int) progress,
  bool Function() cancelled, {
  Directory? directory,
  http.Client? httpClient,
}) async {
  final dir = directory ?? await _directory();
  final client = httpClient ?? http.Client();
  IOSink? sink;
  try {
    final response = await client
        .get(
          Uri.https('huggingface.co', '/api/models/$_repo', {'blobs': 'true'}),
        )
        .timeout(const Duration(seconds: 30));
    if (response.statusCode != 200) {
      throw const HttpException('Manifest unavailable');
    }
    final manifest = jsonDecode(response.body) as Map<String, dynamic>;
    final entry = (manifest['siblings'] as List)
        .cast<Map<String, dynamic>>()
        .firstWhere((entry) => entry['rfilename'] == _filename);
    final lfs = entry['lfs'] as Map<String, dynamic>;
    final total = lfs['size'] as int;
    final digest = lfs['sha256'] as String;
    final revision = manifest['sha'] as String;
    if (total <= 0 ||
        total > 600000000 ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(digest) ||
        !RegExp(r'^[a-f0-9]{40}$').hasMatch(revision)) {
      throw const HttpException('Invalid model manifest');
    }
    final partial = File('${dir.path}/$digest.part');
    var received = await partial.exists() ? await partial.length() : 0;
    if (received > total) {
      await partial.delete();
      received = 0;
    }
    progress(received, total);
    if (cancelled()) return;
    if (received < total) {
      final request = http.Request(
        'GET',
        Uri.https('huggingface.co', '/$_repo/resolve/$revision/$_filename'),
      );
      if (received > 0) request.headers['Range'] = 'bytes=$received-';
      final stream = await client
          .send(request)
          .timeout(const Duration(seconds: 30));
      if (stream.statusCode != 200 && stream.statusCode != 206) {
        throw const HttpException('Download unavailable');
      }
      if (stream.statusCode == 200) received = 0;
      if (stream.statusCode == 206 &&
          stream.headers['content-range'] !=
              'bytes $received-${total - 1}/$total') {
        throw const HttpException('Invalid download range');
      }
      sink = partial.openWrite(
        mode: received == 0 ? FileMode.write : FileMode.append,
      );
      var buffered = 0;
      await for (final chunk in stream.stream.timeout(
        const Duration(seconds: 30),
      )) {
        if (cancelled()) return;
        sink.add(chunk);
        buffered += chunk.length;
        if (buffered >= 1024 * 1024) {
          await sink.flush();
          buffered = 0;
        }
        received += chunk.length;
        if (received > total) {
          throw const HttpException('Invalid download size');
        }
        progress(received, total);
      }
      await sink.flush();
      await sink.close();
      sink = null;
    }
    if (cancelled()) return;
    if (await partial.length() != total ||
        (await sha256.bind(partial.openRead()).first).toString() != digest) {
      await partial.delete();
      throw const HttpException('Model verification failed');
    }
    final target = File('${dir.path}/$_filename');
    if (await target.exists()) await target.delete();
    await partial.rename(target.path);
    await File(
      '${dir.path}/verified.json',
    ).writeAsString(jsonEncode({'size': total, 'sha256': digest}), flush: true);
  } finally {
    await sink?.close();
    client.close();
  }
}
