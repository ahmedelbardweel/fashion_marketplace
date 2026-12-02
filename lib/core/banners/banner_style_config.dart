import 'package:flutter/material.dart';

import '../theme/app_design.dart';

enum BannerLayoutStyle {
  classic('classic', 'كلاسيكي'),
  centered('centered', 'وسطي'),
  imageOnly('image_only', 'صورة كاملة'),
  framed('framed', 'بإطار');

  const BannerLayoutStyle(this.key, this.labelAr);
  final String key;
  final String labelAr;

  static BannerLayoutStyle fromKey(String? raw) {
    final clean = (raw ?? '').trim().toLowerCase();
    for (final v in values) {
      if (v.key == clean) return v;
    }
    return BannerLayoutStyle.classic;
  }
}

enum BannerColorPreset {
  brand('brand', 'لون التطبيق'),
  obsidian('obsidian', 'أسود فحمي'),
  sand('sand', 'رملي دافئ'),
  sky('sky', 'أزرق عصري'),
  rose('rose', 'زهري ناعم'),
  olive('olive', 'زيتوني');

  const BannerColorPreset(this.key, this.labelAr);
  final String key;
  final String labelAr;

  List<Color> gradientColors() => switch (this) {
    BannerColorPreset.brand => [AppColors.primaryDark, AppColors.primary],
    BannerColorPreset.obsidian => const [Color(0xFF111318), Color(0xFF2B2F3A)],
    BannerColorPreset.sand => const [Color(0xFF9E7B56), Color(0xFFC9A984)],
    BannerColorPreset.sky => const [Color(0xFF2563EB), Color(0xFF60A5FA)],
    BannerColorPreset.rose => const [Color(0xFFEC407A), Color(0xFFF48FB1)],
    BannerColorPreset.olive => const [Color(0xFF3F5B40), Color(0xFF688A69)],
  };

  Color swatchColor() => gradientColors().first;

  static BannerColorPreset fromKey(String? raw) {
    final clean = (raw ?? '').trim().toLowerCase();
    for (final v in values) {
      if (v.key == clean) return v;
    }
    return BannerColorPreset.brand;
  }
}

enum BannerOverlayStrength {
  none('none', 'بدون', 0.0, 0.0),
  light('light', 'خفيف', 0.42, 0.14),
  medium('medium', 'متوسط', 0.68, 0.28),
  strong('strong', 'قوي', 0.84, 0.46);

  const BannerOverlayStrength(
    this.key,
    this.labelAr,
    this.startAlpha,
    this.endAlpha,
  );
  final String key;
  final String labelAr;
  final double startAlpha;
  final double endAlpha;

  static BannerOverlayStrength fromKey(String? raw) {
    final clean = (raw ?? '').trim().toLowerCase();
    for (final v in values) {
      if (v.key == clean) return v;
    }
    return BannerOverlayStrength.medium;
  }
}

enum BannerImageFocus {
  top('top', 'أعلى', Alignment.topCenter),
  center('center', 'وسط', Alignment.center),
  bottom('bottom', 'أسفل', Alignment.bottomCenter);

  const BannerImageFocus(this.key, this.labelAr, this.alignment);
  final String key;
  final String labelAr;
  final Alignment alignment;

  static BannerImageFocus fromKey(String? raw) {
    final clean = (raw ?? '').trim().toLowerCase();
    for (final v in values) {
      if (v.key == clean) return v;
    }
    return BannerImageFocus.center;
  }
}

enum BannerCtaStyle {
  solidWhite('solid_white', 'أبيض'),
  glass('glass', 'زجاجي'),
  brand('brand', 'لون التطبيق');

  const BannerCtaStyle(this.key, this.labelAr);
  final String key;
  final String labelAr;

  static BannerCtaStyle fromKey(String? raw) {
    final clean = (raw ?? '').trim().toLowerCase();
    for (final v in values) {
      if (v.key == clean) return v;
    }
    return BannerCtaStyle.solidWhite;
  }
}

enum BannerTargetType {
  defaultAction('default', 'افتراضي'),
  offers('offers', 'صفحة العروض'),
  catalog('catalog', 'كل المنتجات'),
  shop('shop', 'صفحة محل'),
  category('category', 'تصنيف محدد'),
  product('product', 'منتج محدد');

  const BannerTargetType(this.key, this.labelAr);
  final String key;
  final String labelAr;

  static BannerTargetType fromKey(String? raw) {
    final clean = (raw ?? '').trim().toLowerCase();
    for (final v in values) {
      if (v.key == clean) return v;
    }
    return BannerTargetType.defaultAction;
  }
}

enum BannerAudienceStyle {
  all('all', 'الجميع'),
  men('men', 'رجالي'),
  women('women', 'نسائي');

  const BannerAudienceStyle(this.key, this.labelAr);
  final String key;
  final String labelAr;

  bool matches(AppBrandStyle current) => switch (this) {
    BannerAudienceStyle.all => true,
    BannerAudienceStyle.men => current == AppBrandStyle.men,
    BannerAudienceStyle.women => current == AppBrandStyle.women,
  };

  static BannerAudienceStyle fromKey(String? raw) {
    final clean = (raw ?? '').trim().toLowerCase();
    for (final v in values) {
      if (v.key == clean) return v;
    }
    return BannerAudienceStyle.all;
  }
}

/// Quick preset badge chips shown inside the banner editor.
const List<String> kBannerQuickBadges = [
  'عرض خاص',
  'وصل حديثاً',
  'خصم حتى 50%',
  'توصيل مجاني',
  'تشكيلة الموسم',
  'عرض محدود',
];

/// Visual customization metadata persisted in `public.banners.style_config`.
class BannerStyleConfig {
  const BannerStyleConfig({
    this.layout = BannerLayoutStyle.classic,
    this.colorPreset = BannerColorPreset.brand,
    this.overlayStrength = BannerOverlayStrength.medium,
    this.imageFocus = BannerImageFocus.center,
    this.badgeText,
    this.showBadge = true,
    this.ctaStyle = BannerCtaStyle.solidWhite,
    this.showCta = true,
  });

  static const BannerStyleConfig defaults = BannerStyleConfig();

  final BannerLayoutStyle layout;
  final BannerColorPreset colorPreset;
  final BannerOverlayStrength overlayStrength;
  final BannerImageFocus imageFocus;
  final String? badgeText;
  final bool showBadge;
  final BannerCtaStyle ctaStyle;
  final bool showCta;

  factory BannerStyleConfig.fromMap(dynamic raw) {
    if (raw is! Map) return defaults;
    final map = Map<String, dynamic>.from(raw);
    final rawBadge = (map['badge_text'] as String?)?.trim();
    return BannerStyleConfig(
      layout: BannerLayoutStyle.fromKey(map['layout'] as String?),
      colorPreset: BannerColorPreset.fromKey(map['color_preset'] as String?),
      overlayStrength: BannerOverlayStrength.fromKey(
        map['overlay_strength'] as String?,
      ),
      imageFocus: BannerImageFocus.fromKey(map['image_focus'] as String?),
      badgeText: (rawBadge == null || rawBadge.isEmpty) ? null : rawBadge,
      showBadge: map['show_badge'] as bool? ?? true,
      ctaStyle: BannerCtaStyle.fromKey(map['cta_style'] as String?),
      showCta: map['show_cta'] as bool? ?? true,
    );
  }

  Map<String, dynamic> toMap() => {
    'layout': layout.key,
    'color_preset': colorPreset.key,
    'overlay_strength': overlayStrength.key,
    'image_focus': imageFocus.key,
    if (badgeText != null && badgeText!.trim().isNotEmpty)
      'badge_text': badgeText!.trim(),
    'show_badge': showBadge,
    'cta_style': ctaStyle.key,
    'show_cta': showCta,
  };

  BannerStyleConfig copyWith({
    BannerLayoutStyle? layout,
    BannerColorPreset? colorPreset,
    BannerOverlayStrength? overlayStrength,
    BannerImageFocus? imageFocus,
    String? badgeText,
    bool clearBadgeText = false,
    bool? showBadge,
    BannerCtaStyle? ctaStyle,
    bool? showCta,
  }) {
    return BannerStyleConfig(
      layout: layout ?? this.layout,
      colorPreset: colorPreset ?? this.colorPreset,
      overlayStrength: overlayStrength ?? this.overlayStrength,
      imageFocus: imageFocus ?? this.imageFocus,
      badgeText: clearBadgeText ? null : (badgeText ?? this.badgeText),
      showBadge: showBadge ?? this.showBadge,
      ctaStyle: ctaStyle ?? this.ctaStyle,
      showCta: showCta ?? this.showCta,
    );
  }
}
