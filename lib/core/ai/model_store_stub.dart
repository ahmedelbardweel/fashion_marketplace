Future<bool> hasModelFast() async => false;
Future<bool> hasModel() async => false;
Future<String> verifiedModelPath() async => throw UnsupportedError('Use the mobile app.');
Future<void> downloadModel(
  void Function(int, int) progress,
  bool Function() cancelled,
) async {
  throw UnsupportedError('Model download requires a native device.');
}
