import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:skeletonizer/skeletonizer.dart';

import '../offline/offline_image_cache_service.dart';
import '../network/network_guard.dart';
import '../performance/app_performance_profile.dart';
import 'app_empty.dart';
import '../theme/app_design.dart';

export 'package:skeletonizer/skeletonizer.dart' show Bone;

/// Skeletons reuse the real page builder; placeholders never enter providers.
class AppSkeleton extends StatelessWidget {
  const AppSkeleton({super.key, required this.child, this.enabled = true});
  final Widget child;
  final bool enabled;

  static bool isActive(BuildContext context) =>
      Skeletonizer.maybeOf(context)?.enabled ?? false;

  @override
  Widget build(BuildContext context) {
    final baseTheme = Theme.of(context);
    return Semantics(
      label: enabled ? 'جارٍ التحميل'.tr : null,
      child: ExcludeSemantics(
        excluding: enabled,
        child: ExcludeFocus(
          excluding: enabled,
          child: Theme(
            data: enabled
                ? baseTheme.copyWith(
                    switchTheme: SwitchThemeData(
                      thumbColor: WidgetStatePropertyAll(
                        SkeletonDesign.highlight,
                      ),
                      trackColor: WidgetStatePropertyAll(SkeletonDesign.base),
                      trackOutlineColor: WidgetStatePropertyAll(
                        AppColors.border,
                      ),
                    ),
                    elevatedButtonTheme: ElevatedButtonThemeData(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: SkeletonDesign.base,
                        foregroundColor: SkeletonDesign.highlight,
                        disabledBackgroundColor: SkeletonDesign.base,
                        elevation: 0,
                      ),
                    ),
                    filledButtonTheme: FilledButtonThemeData(
                      style: FilledButton.styleFrom(
                        backgroundColor: SkeletonDesign.base,
                        foregroundColor: SkeletonDesign.highlight,
                        disabledBackgroundColor: SkeletonDesign.base,
                        elevation: 0,
                      ),
                    ),
                    chipTheme: baseTheme.chipTheme.copyWith(
                      selectedColor: SkeletonDesign.base,
                      backgroundColor: SkeletonDesign.base,
                      side: BorderSide(color: AppColors.border),
                    ),
                  )
                : baseTheme,
            child: Skeletonizer(
              enabled: enabled,
              effect: ShimmerEffect(
                baseColor: SkeletonDesign.base,
                highlightColor: SkeletonDesign.highlight,
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : SkeletonDesign.duration,
              ),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

extension SkeletonAsyncValue<T> on AsyncValue<T> {
  Widget skeletonWhen({
    required T placeholder,
    required Widget Function(T) data,
    required Widget Function(Object, StackTrace) error,
    bool skipLoadingOnReload = true,
    bool skipLoadingOnRefresh = true,
    VoidCallback? onRetry,
  }) => when(
    skipLoadingOnReload: skipLoadingOnReload,
    skipLoadingOnRefresh: skipLoadingOnRefresh,
    skipError: hasValue,
    data: (value) => AppSkeleton(
      enabled: false,
      child: Builder(builder: (_) => data(value)),
    ),
    error: onRetry == null
        ? error
        : (failure, stack) => AppErrorView.fromError(
            error: failure,
            message: AppErrorMapper.message(failure, fallback: ''),
            onRetry: onRetry,
          ),
    loading: () => AppSkeleton(
      enabled: true,
      child: Builder(builder: (_) => data(placeholder)),
    ),
  );
}

/// Offline-capable network image widget with persistent disk caching and
/// automatic skeleton placeholder while loading.
class AppNetworkImage extends StatefulWidget {
  const AppNetworkImage(
    this.url, {
    super.key,
    this.width,
    this.height,
    this.fit,
    this.errorBuilder,
    this.cacheWidth,
    this.cacheHeight,
    this.fullResolution = false,
    this.color,
    this.colorBlendMode,
    this.alignment = Alignment.center,
    this.contentPadding = EdgeInsets.zero,
  });
  final String url;
  final double? width, height;
  final BoxFit? fit;
  final ImageErrorWidgetBuilder? errorBuilder;
  final int? cacheWidth, cacheHeight;

  /// Set `true` only for pinch-to-zoom fullscreen viewers where original
  /// unscaled pixels are desired; everywhere else a smart physical-pixel cap
  /// prevents 4K bitmaps from bloating RAM on low-end devices.
  final bool fullResolution;
  final Color? color;
  final BlendMode? colorBlendMode;
  final AlignmentGeometry alignment;
  final EdgeInsetsGeometry contentPadding;

  @override
  State<AppNetworkImage> createState() => _AppNetworkImageState();
}

class _AppNetworkImageState extends State<AppNetworkImage> {
  File? _cachedFile;
  bool _resolvingDisk = false;

  @override
  void initState() {
    super.initState();
    _resolveFromCacheOrDownload();
  }

  @override
  void didUpdateWidget(covariant AppNetworkImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) {
      _cachedFile = null;
      _resolvingDisk = false;
      _resolveFromCacheOrDownload();
    }
  }

  void _resolveFromCacheOrDownload() {
    if (kIsWeb || widget.url.trim().isEmpty) return;

    final syncFile = OfflineImageCacheService.instance.getCachedFileSync(
      widget.url,
    );
    if (syncFile != null) {
      _cachedFile = syncFile;
      return;
    }

    // getOrDownloadFile also joins initialization during cold startup.
    _resolvingDisk = true;
    final targetUrl = widget.url;
    OfflineImageCacheService.instance.getOrDownloadFile(targetUrl).then((file) {
      if (!mounted || widget.url != targetUrl) return;
      setState(() {
        _cachedFile = file;
        _resolvingDisk = false;
      });
    });
  }

  Widget _bone() => Bone(width: widget.width, height: widget.height);

  Widget _wrapPadding(Widget child) {
    if (widget.contentPadding == EdgeInsets.zero) return child;
    return Padding(padding: widget.contentPadding, child: child);
  }

  Widget _buildError(BuildContext context, Object error, StackTrace? stack) {
    if (widget.errorBuilder != null) {
      return _wrapPadding(widget.errorBuilder!(context, error, stack));
    }
    return _wrapPadding(
      SizedBox(
        width: widget.width,
        height: widget.height,
        child: const Center(child: Icon(Icons.broken_image_outlined)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (Skeletonizer.maybeOf(context)?.enabled ?? false) return _bone();

    final perf = AppPerformanceProfile.instance;
    int? resolvedCacheWidth = widget.cacheWidth;
    int? resolvedCacheHeight = widget.cacheHeight;
    if (!widget.fullResolution &&
        resolvedCacheWidth == null &&
        resolvedCacheHeight == null) {
      final dpr = MediaQuery.devicePixelRatioOf(context).clamp(1.0, 2.5);
      final cap = perf.defaultImageCacheWidth;
      if (widget.width != null &&
          widget.width!.isFinite &&
          widget.width! > 0) {
        resolvedCacheWidth = (widget.width! * dpr).round().clamp(64, cap);
      } else if (widget.height != null &&
          widget.height!.isFinite &&
          widget.height! > 0) {
        resolvedCacheHeight = (widget.height! * dpr).round().clamp(64, cap);
      } else {
        resolvedCacheWidth = cap;
      }
    }
    final filterQuality = perf.isLowEnd
        ? FilterQuality.low
        : FilterQuality.medium;

    // The URL is resolved on mount/change. Parent rebuilds during a download
    // should not hash the URL and query the file system on every frame.
    final file = _cachedFile;

    if (file != null) {
      return _wrapPadding(
        Image.file(
          file,
          width: widget.width,
          height: widget.height,
          fit: widget.fit,
          cacheWidth: resolvedCacheWidth,
          cacheHeight: resolvedCacheHeight,
          filterQuality: filterQuality,
          gaplessPlayback: true,
          color: widget.color,
          colorBlendMode: widget.colorBlendMode,
          alignment: widget.alignment,
          errorBuilder: _buildError,
        ),
      );
    }

    if (_resolvingDisk) {
      return AppSkeleton(child: _bone());
    }

    // Fall back to the network when disk caching is unavailable.
    return Image.network(
      widget.url,
      width: widget.width,
      height: widget.height,
      fit: widget.fit,
      cacheWidth: resolvedCacheWidth,
      cacheHeight: resolvedCacheHeight,
      filterQuality: filterQuality,
      gaplessPlayback: true,
      color: widget.color,
      colorBlendMode: widget.colorBlendMode,
      alignment: widget.alignment,
      errorBuilder: widget.errorBuilder == null ? null : _buildError,
      frameBuilder: (context, child, frame, synchronous) {
        if (!synchronous && frame == null) return AppSkeleton(child: _bone());
        return _wrapPadding(child);
      },
    );
  }
}

/// Busy actions retain their label and size instead of becoming a spinner.
class AppBusyLabel extends StatelessWidget {
  const AppBusyLabel({super.key, this.label = 'جارٍ التنفيذ…'});
  final String label;
  @override
  Widget build(BuildContext context) => AppSkeleton(child: Text(label.tr));
}
