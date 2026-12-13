sealed class MediaCacheState {
  const MediaCacheState();
}

final class MediaRemoteOnly extends MediaCacheState {
  const MediaRemoteOnly({required this.assetKey, required this.version});

  final String assetKey;
  final int version;
}

final class MediaDownloading extends MediaCacheState {
  const MediaDownloading({
    required this.assetKey,
    required this.version,
    required this.progress,
  });

  final String assetKey;
  final int version;
  final double progress;
}

final class MediaReady extends MediaCacheState {
  const MediaReady({
    required this.assetKey,
    required this.version,
    required this.localPath,
  });

  final String assetKey;
  final int version;
  final String localPath;
}

final class MediaStale extends MediaCacheState {
  const MediaStale({
    required this.assetKey,
    required this.cachedVersion,
    required this.latestVersion,
  });

  final String assetKey;
  final int cachedVersion;
  final int latestVersion;
}

final class MediaDownloadFailed extends MediaCacheState {
  const MediaDownloadFailed({
    required this.assetKey,
    required this.version,
    required this.errorCode,
  });

  final String assetKey;
  final int version;
  final String errorCode;
}
