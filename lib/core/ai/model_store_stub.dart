Future<bool> hasModel() async => false;
Future<void> downloadModel(
  void Function(int, int) progress,
  bool Function() cancelled,
) async {
  throw UnsupportedError('Model download requires a native device.');
}
