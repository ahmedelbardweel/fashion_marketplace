import 'package:flutter/material.dart';

import '../l10n/auto_translate_service.dart';
import '../theme/app_design.dart';
import 'banner_studio_models.dart';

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
    BannerColorPreset.brand => AppColors.isDark
        ? const [Color(0xFF0D0D0F), Color(0xFF28282C)]
        : const [Color(0xFF111111), Color(0xFF333336)],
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

enum BannerTitleSize {
  small('small', 'صغير', 17.0),
  medium('medium', 'متوسط', 21.0),
  large('large', 'كبير', 25.0),
  xlarge('xlarge', 'ضخم', 29.0);

  const BannerTitleSize(this.key, this.labelAr, this.fontSize);
  final String key;
  final String labelAr;
  final double fontSize;

  static BannerTitleSize fromKey(String? raw) {
    final clean = (raw ?? '').trim().toLowerCase();
    for (final v in values) {
      if (v.key == clean) return v;
    }
    return BannerTitleSize.medium;
  }
}

enum BannerSubtitleSize {
  small('small', 'صغير', 11.5),
  medium('medium', 'متوسط', 13.0),
  large('large', 'كبير', 15.0);

  const BannerSubtitleSize(this.key, this.labelAr, this.fontSize);
  final String key;
  final String labelAr;
  final double fontSize;

  static BannerSubtitleSize fromKey(String? raw) {
    final clean = (raw ?? '').trim().toLowerCase();
    for (final v in values) {
      if (v.key == clean) return v;
    }
    return BannerSubtitleSize.medium;
  }
}

enum BannerFontWeightStyle {
  normal('normal', 'عادي', FontWeight.w500),
  semiBold('semi_bold', 'متوسط', FontWeight.w600),
  bold('bold', 'عريض', FontWeight.w700),
  extraBold('extra_bold', 'عريض جداً', FontWeight.w800);

  const BannerFontWeightStyle(this.key, this.labelAr, this.fontWeight);
  final String key;
  final String labelAr;
  final FontWeight fontWeight;

  static BannerFontWeightStyle fromKey(String? raw) {
    final clean = (raw ?? '').trim().toLowerCase();
    for (final v in values) {
      if (v.key == clean) return v;
    }
    return BannerFontWeightStyle.extraBold;
  }
}

enum BannerTextColorPreset {
  white('white', 'أبيض', Color(0xFFFFFFFF), false),
  cream('cream', 'كريمي', Color(0xFFFFF7E6), false),
  gold('gold', 'ذهبي', Color(0xFFFDE68A), false),
  charcoal('charcoal', 'داكن', Color(0xFF111318), true);

  const BannerTextColorPreset(
    this.key,
    this.labelAr,
    this.titleColor,
    this.isDarkText,
  );
  final String key;
  final String labelAr;
  final Color titleColor;
  final bool isDarkText;

  Color get subtitleColor => titleColor.withValues(alpha: isDarkText ? 0.78 : 0.88);
  Color get badgeBackground => isDarkText
      ? Colors.black.withValues(alpha: 0.10)
      : Colors.white.withValues(alpha: 0.18);

  static BannerTextColorPreset fromKey(String? raw) {
    final clean = (raw ?? '').trim().toLowerCase();
    for (final v in values) {
      if (v.key == clean) return v;
    }
    return BannerTextColorPreset.white;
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

  bool matches(AppBrandStyle current) => true;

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

/// Visual & typography customization metadata persisted in `public.banners.style_config`.
class BannerStyleConfig {
  const BannerStyleConfig({
    this.layout = BannerLayoutStyle.classic,
    this.colorPreset = BannerColorPreset.brand,
    this.overlayStrength = BannerOverlayStrength.medium,
    this.imageFocus = BannerImageFocus.center,
    this.badgeText,
    this.badgeTextEn,
    this.showBadge = true,
    this.ctaStyle = BannerCtaStyle.solidWhite,
    this.showCta = true,
    this.titleSize = BannerTitleSize.medium,
    this.subtitleSize = BannerSubtitleSize.medium,
    this.titleWeight = BannerFontWeightStyle.extraBold,
    this.subtitleBold = false,
    this.textColor = BannerTextColorPreset.white,
    this.textShadow = false,
    this.studioScene,
  });

  static const BannerStyleConfig defaults = BannerStyleConfig();

  final BannerLayoutStyle layout;
  final BannerColorPreset colorPreset;
  final BannerOverlayStrength overlayStrength;
  final BannerImageFocus imageFocus;
  final String? badgeText;
  final String? badgeTextEn;
  final bool showBadge;
  final BannerCtaStyle ctaStyle;
  final bool showCta;
  final BannerTitleSize titleSize;
  final BannerSubtitleSize subtitleSize;
  final BannerFontWeightStyle titleWeight;
  final bool subtitleBold;
  final BannerTextColorPreset textColor;
  final bool textShadow;
  final BannerStudioScene? studioScene;

  String? get localizedBadgeText {
    final ar = badgeText?.trim();
    if (ar == null || ar.isEmpty) return null;
    return AutoTranslateService.localizedText(ar: ar, en: badgeTextEn);
  }

  factory BannerStyleConfig.fromMap(dynamic raw) {
    if (raw is! Map) return defaults;
    final map = Map<String, dynamic>.from(raw);
    final rawBadge = (map['badge_text'] as String?)?.trim();
    final rawBadgeEn = (map['badge_text_en'] as String?)?.trim();
    final rawStudio = map['studio_scene'];
    return BannerStyleConfig(
      layout: BannerLayoutStyle.fromKey(map['layout'] as String?),
      colorPreset: BannerColorPreset.fromKey(map['color_preset'] as String?),
      overlayStrength: BannerOverlayStrength.fromKey(
        map['overlay_strength'] as String?,
      ),
      imageFocus: BannerImageFocus.fromKey(map['image_focus'] as String?),
      badgeText: (rawBadge == null || rawBadge.isEmpty) ? null : rawBadge,
      badgeTextEn: (rawBadgeEn == null || rawBadgeEn.isEmpty)
          ? null
          : rawBadgeEn,
      showBadge: map['show_badge'] as bool? ?? true,
      ctaStyle: BannerCtaStyle.fromKey(map['cta_style'] as String?),
      showCta: map['show_cta'] as bool? ?? true,
      titleSize: BannerTitleSize.fromKey(map['title_size'] as String?),
      subtitleSize: BannerSubtitleSize.fromKey(map['subtitle_size'] as String?),
      titleWeight: BannerFontWeightStyle.fromKey(
        map['title_weight'] as String?,
      ),
      subtitleBold: map['subtitle_bold'] as bool? ?? false,
      textColor: BannerTextColorPreset.fromKey(map['text_color'] as String?),
      textShadow: map['text_shadow'] as bool? ?? false,
      studioScene: rawStudio is Map
          ? BannerStudioScene.fromMap(rawStudio)
          : null,
    );
  }

  Map<String, dynamic> toMap() => {
    'layout': layout.key,
    'color_preset': colorPreset.key,
    'overlay_strength': overlayStrength.key,
    'image_focus': imageFocus.key,
    if (badgeText != null && badgeText!.trim().isNotEmpty)
      'badge_text': badgeText!.trim(),
    if (badgeTextEn != null && badgeTextEn!.trim().isNotEmpty)
      'badge_text_en': badgeTextEn!.trim(),
    'show_badge': showBadge,
    'cta_style': ctaStyle.key,
    'show_cta': showCta,
    'title_size': titleSize.key,
    'subtitle_size': subtitleSize.key,
    'title_weight': titleWeight.key,
    'subtitle_bold': subtitleBold,
    'text_color': textColor.key,
    'text_shadow': textShadow,
    if (studioScene != null) 'studio_scene': studioScene!.toMap(),
  };

  BannerStyleConfig copyWith({
    BannerLayoutStyle? layout,
    BannerColorPreset? colorPreset,
    BannerOverlayStrength? overlayStrength,
    BannerImageFocus? imageFocus,
    String? badgeText,
    bool clearBadgeText = false,
    String? badgeTextEn,
    bool clearBadgeTextEn = false,
    bool? showBadge,
    BannerCtaStyle? ctaStyle,
    bool? showCta,
    BannerTitleSize? titleSize,
    BannerSubtitleSize? subtitleSize,
    BannerFontWeightStyle? titleWeight,
    bool? subtitleBold,
    BannerTextColorPreset? textColor,
    bool? textShadow,
    BannerStudioScene? studioScene,
    bool clearStudioScene = false,
  }) {
    return BannerStyleConfig(
      layout: layout ?? this.layout,
      colorPreset: colorPreset ?? this.colorPreset,
      overlayStrength: overlayStrength ?? this.overlayStrength,
      imageFocus: imageFocus ?? this.imageFocus,
      badgeText: clearBadgeText ? null : (badgeText ?? this.badgeText),
      badgeTextEn: clearBadgeTextEn
          ? null
          : (badgeTextEn ?? this.badgeTextEn),
      showBadge: showBadge ?? this.showBadge,
      ctaStyle: ctaStyle ?? this.ctaStyle,
      showCta: showCta ?? this.showCta,
      titleSize: titleSize ?? this.titleSize,
      subtitleSize: subtitleSize ?? this.subtitleSize,
      titleWeight: titleWeight ?? this.titleWeight,
      subtitleBold: subtitleBold ?? this.subtitleBold,
      textColor: textColor ?? this.textColor,
      textShadow: textShadow ?? this.textShadow,
      studioScene: clearStudioScene ? null : (studioScene ?? this.studioScene),
    );
  }
}
