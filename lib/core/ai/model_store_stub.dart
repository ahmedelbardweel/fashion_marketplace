import 'download_state.dart';

Future<String> verifiedModelPath() async =>
    throw UnsupportedError('Use the mobile app.');

class ModelTransfer {
  ModelTransfer(DownloadUpdate update);
  Future<void> restore() async {}
  Future<void> download() async {}
  Future<bool> pause() async => false;
  Future<void> cancelPendingIfUnused() async {}
}
