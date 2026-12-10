import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_design.dart';
import '../utils/app_haptics.dart';

/// Globally wraps the app so:
/// 1. Tapping outside any focused input field smoothly hides the keyboard.
/// 2. Whenever the soft keyboard is visible on iOS or Android (especially on
///    iOS numeric/decimal keyboards that lack a native "Done" key, or multiline
///    fields), a compact native-style "تم / Done" bar appears right above the
///    keyboard so the user can always close the keyboard directly from it.
class KeyboardDismissHost extends StatelessWidget {
  const KeyboardDismissHost({
    super.key,
    required this.child,
  });

  final Widget child;

  static void hideKeyboard() {
    FocusManager.instance.primaryFocus?.unfocus();
    SystemChannels.textInput.invokeMethod<void>('TextInput.hide');
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final keyboardOpen = bottomInset > 80;

    return Stack(
      alignment: Alignment.bottomCenter,
      children: [
        child,
        if (keyboardOpen)
          Positioned(
            left: 0,
            right: 0,
            bottom: bottomInset,
            child: IgnorePointer(
              ignoring: !keyboardOpen,
              child: Container(
                height: 38,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: AppColors.surface.withValues(alpha: 0.96),
                  border: Border(
                    top: BorderSide(color: AppColors.border, width: 0.8),
                  ),
                ),
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: TextButton.icon(
                    onPressed: AppHaptics.action(hideKeyboard),
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.primaryDark,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 2,
                      ),
                      minimumSize: const Size(0, 30),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    icon: const Icon(
                      Icons.keyboard_hide_rounded,
                      size: 18,
                    ),
                    label: Text(
                      'تم'.tr,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: AppFont.bold,
                        color: AppColors.primaryDark,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
