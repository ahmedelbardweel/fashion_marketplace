import 'package:flutter/material.dart';

import '../theme/app_design.dart';
import 'app_error_view.dart';
import 'app_skeleton.dart';

export 'app_error_view.dart';

/// Empty / info / error state with an icon, a title and an optional message + action.
/// When [icon] is [AppIcons.error] or [error] is provided, automatically renders
/// the lightweight monochrome editorial [AppErrorView] (Offline vs Server Glitch).
class AppEmpty extends StatelessWidget {
  const AppEmpty({
    super.key,
    required this.message,
    this.title,
    this.icon = AppIcons.inbox,
    this.actionLabel,
    this.onAction,
    this.error,
    this.compact = false,
  });

  final String message;
  final String? title;
  final IconData icon;
  final String? actionLabel;
  final VoidCallback? onAction;
  final Object? error;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    if (error != null || icon == AppIcons.error) {
      return AppErrorView.fromError(
        error: error,
        title: title,
        message: message,
        actionLabel: actionLabel,
        onRetry: onAction,
        compact: compact,
      );
    }

    final theme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(
        vertical: AppSpacing.xl,
        horizontal: AppSpacing.lg,
      ),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: EmptyStateDesign.iconCircleSize,
              height: EmptyStateDesign.iconCircleSize,
              decoration: BoxDecoration(
                color: EmptyStateDesign.iconCircleBackground,
                shape: BoxShape.circle,
              ),
              child: Icon(
                icon,
                size: EmptyStateDesign.iconSize,
                color: EmptyStateDesign.iconColor,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            if (title != null) ...[
              Text(
                AppLang.tr(title!),
                textAlign: TextAlign.center,
                style: theme.titleMedium?.copyWith(
                  fontSize: EmptyStateDesign.titleSize,
                  fontWeight: EmptyStateDesign.titleWeight,
                  color: EmptyStateDesign.titleColor,
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
            ],
            Text(
              AppLang.tr(message),
              textAlign: TextAlign.center,
              style: theme.bodyMedium?.copyWith(
                color: title == null
                    ? EmptyStateDesign.titleColor
                    : EmptyStateDesign.messageColor,
              ),
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: AppSpacing.lg),
              ElevatedButton(
                onPressed: onAction,
                style: ElevatedButton.styleFrom(
                  minimumSize: const Size(180, ButtonDesign.height),
                ),
                child: Text(AppLang.tr(actionLabel!)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Section title with an optional trailing text action ("عرض الكل").
class AppSectionHeader extends StatelessWidget {
  const AppSectionHeader({
    super.key,
    required this.title,
    this.actionLabel,
    this.onAction,
    this.padding = AppSpacing.pageHorizontal,
  });

  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: Row(
        children: [
          Expanded(
            child: Text(
              AppLang.tr(title),
              style: TextStyle(
                fontSize: SectionDesign.titleSize,
                fontWeight: SectionDesign.titleWeight,
                color: SectionDesign.titleColor,
              ),
            ),
          ),
          if (actionLabel != null && onAction != null)
            TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(
                foregroundColor: SectionDesign.actionColor,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.xs,
                  vertical: 2,
                ),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(
                AppLang.tr(actionLabel!),
                style: const TextStyle(
                  fontSize: SectionDesign.actionSize,
                  fontWeight: SectionDesign.actionWeight,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Tone for [AppStatusBadge].
enum BadgeTone { neutral, primary, success, warning, error }

/// Small pill used for statuses (order status, stock, etc.).
class AppStatusBadge extends StatelessWidget {
  const AppStatusBadge({
    super.key,
    required this.label,
    this.tone = BadgeTone.neutral,
  });

  final String label;
  final BadgeTone tone;

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (tone) {
      BadgeTone.neutral => (
        BadgeDesign.neutralBackground,
        BadgeDesign.neutralText,
      ),
      BadgeTone.primary => (
        BadgeDesign.primaryBackground,
        BadgeDesign.primaryText,
      ),
      BadgeTone.success => (
        BadgeDesign.successBackground,
        BadgeDesign.successText,
      ),
      BadgeTone.warning => (
        BadgeDesign.warningBackground,
        BadgeDesign.warningText,
      ),
      BadgeTone.error => (BadgeDesign.errorBackground, BadgeDesign.errorText),
    };
    final isSkeleton = AppSkeleton.isActive(context);
    return Container(
      padding: BadgeDesign.padding,
      decoration: BoxDecoration(
        color: isSkeleton ? SkeletonDesign.base : bg,
        borderRadius: BorderRadius.circular(BadgeDesign.radius),
      ),
      child: Text(
        AppLang.tr(label),
        style: TextStyle(
          color: fg,
          fontSize: BadgeDesign.textSize,
          fontWeight: BadgeDesign.textWeight,
        ),
      ),
    );
  }
}
