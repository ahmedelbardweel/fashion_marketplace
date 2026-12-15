enum AssistantDownloadState {
  checking,
  missing,
  downloading,
  verifying,
  paused,
  downloaded,
  failed,
}

typedef DownloadUpdate =
    void Function(AssistantDownloadState state, int received, int total);
