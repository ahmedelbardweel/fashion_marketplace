import 'dart:async';

import 'package:translator/translator.dart';

import 'app_translations.dart';

typedef TranslationBackend = Future<String?> Function(String arabicText);

/// Professional Arabic -> English auto-translation engine used on Save
/// (`Translate-on-Save`) and Admin Backfill.
///
/// Combines:
/// 1) A curated Fashion & Gaza Marketplace editorial glossary (0ms, exact).
/// 2) Google Translate neural translation via `translator` (full cloud NMT,
///    zero API key, zero APK bloat, works across Android/iOS/Web).
/// 3) Clean Title-Case / Sentence-Case formatting + in-memory caching +
///    non-blocking 5s timeout so saving never fails when offline.
class AutoTranslateService {
  AutoTranslateService({this.backend});

  static final AutoTranslateService instance = AutoTranslateService();

  static final RegExp _arabicRegex = RegExp(r'[\u0600-\u06FF]');
  static final RegExp _multiSpaceRegex = RegExp(r'\s+');
  static final RegExp _latinWordRegex = RegExp(r"[A-Za-z0-9]+('[A-Za-z]+)?");
  static final RegExp _trailingCodeRegex = RegExp(r'\s*(#\d+)$');
  static final RegExp _seededDescRegex = RegExp(
    r'^منتج اختبار ضغط رقم\s+(\d+)\s+بخامة عالية الجودة\.?$',
  );

  static final GoogleTranslator _googleTranslator = GoogleTranslator();
  static final Map<String, String> _cache = <String, String>{};

  final TranslationBackend? backend;

  /// Returns true if [text] contains any Arabic characters.
  static bool hasArabic(String? text) {
    if (text == null || text.trim().isEmpty) return false;
    return _arabicRegex.hasMatch(text);
  }

  /// Resolves the best display string for the active app language.
  /// - In Arabic mode: returns [ar] untouched.
  /// - In English mode: prefers persisted [en] if non-empty, otherwise checks
  ///   the fashion glossary and static [AppLang.tr] dictionary before falling
  ///   back to [ar].
  static String localizedText({required String ar, String? en}) {
    if (!AppLang.isEn) return ar;
    final cleanEn = en?.trim();
    if (cleanEn != null && cleanEn.isNotEmpty) return cleanEn;
    final glossaryHit = _lookupGlossary(ar);
    if (glossaryHit != null) return glossaryHit;
    return AppLang.tr(ar);
  }

  /// Translates [text] from Arabic to polished English.
  /// Returns `null` if [text] is null/empty or translation is unavailable offline.
  /// If [text] has no Arabic characters, returns the cleaned original text as-is.
  Future<String?> translateToEnglish(
    String? text, {
    bool titleCase = false,
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final clean = text?.trim().replaceAll(_multiSpaceRegex, ' ');
    if (clean == null || clean.isEmpty) return null;

    if (!hasArabic(clean)) {
      return clean;
    }

    // 1) Exact Fashion & Marketplace Glossary hit (0ms, editorial quality)
    final glossaryHit = _lookupGlossary(clean);
    if (glossaryHit != null) {
      return titleCase ? _toTitleCase(glossaryHit) : glossaryHit;
    }

    // 2) Static app dictionary hit (0ms)
    final staticHit = AppLang.tr(clean);
    if (staticHit != clean && !hasArabic(staticHit)) {
      return titleCase ? _toTitleCase(staticHit) : staticHit;
    }

    // 3) In-memory cache hit
    final cacheKey = '${titleCase ? 'T' : 'S'}:$clean';
    final cached = _cache[cacheKey];
    if (cached != null) return cached;

    // 4) Neural translation via `translator` (or injected test backend)
    try {
      final raw = await _runBackend(clean).timeout(timeout);
      final polished = _polishOutput(raw, titleCase: titleCase);
      if (polished != null && polished.isNotEmpty) {
        _cache[cacheKey] = polished;
        return polished;
      }
    } catch (_) {
      // Non-blocking: never prevent merchant/admin from saving if offline
    }
    return null;
  }

  /// Translates multiple named fields concurrently for fast Translate-on-Save.
  /// Preserves any existing [existingEn] value if explicitly provided.
  Future<Map<String, String?>> translateFields(
    Map<String, ({String? ar, String? existingEn, bool titleCase})> fields,
  ) async {
    final entries = fields.entries.toList();
    final results = await Future.wait(
      entries.map((entry) async {
        final existing = entry.value.existingEn?.trim();
        if (existing != null && existing.isNotEmpty) {
          return MapEntry<String, String?>(entry.key, existing);
        }
        final translated = await translateToEnglish(
          entry.value.ar,
          titleCase: entry.value.titleCase,
        );
        return MapEntry<String, String?>(entry.key, translated);
      }),
    );
    return Map<String, String?>.fromEntries(results);
  }

  Future<String?> _runBackend(String arabicText) async {
    if (backend != null) {
      return backend!(arabicText);
    }
    final translation = await _googleTranslator.translate(
      arabicText,
      from: 'ar',
      to: 'en',
    );
    return translation.text;
  }

  static String? _polishOutput(String? raw, {required bool titleCase}) {
    if (raw == null) return null;
    var out = raw.trim().replaceAll(_multiSpaceRegex, ' ');
    if (out.isEmpty) return null;
    if (titleCase) {
      out = _toTitleCase(out);
    } else if (out.length > 1) {
      out = out[0].toUpperCase() + out.substring(1);
    }
    return out;
  }

  static const Set<String> _minorWords = {
    'a',
    'an',
    'and',
    'as',
    'at',
    'by',
    'for',
    'from',
    'in',
    'of',
    'on',
    'or',
    'the',
    'to',
    'with',
  };

  static String _toTitleCase(String input) {
    var wordIndex = 0;
    return input.replaceAllMapped(_latinWordRegex, (match) {
      final word = match.group(0)!;
      final currentIndex = wordIndex++;
      // Keep acronyms / size codes like XL, XXL, VIP, LED uppercase
      if (word.length <= 4 && word == word.toUpperCase() && word.length > 1) {
        return word;
      }
      final lower = word.toLowerCase();
      if (currentIndex > 0 && _minorWords.contains(lower)) {
        return lower;
      }
      return lower[0].toUpperCase() + lower.substring(1);
    });
  }

  static String? _lookupGlossary(String raw) {
    final key = raw.trim().replaceAll(_multiSpaceRegex, ' ');
    if (key.isEmpty) return null;

    final direct = _fashionGlossary[key];
    if (direct != null) return direct;

    final seededMatch = _seededDescRegex.firstMatch(key);
    if (seededMatch != null) {
      return 'High-quality fashion item #${seededMatch.group(1)}.';
    }

    // Preserve trailing item number suffixes like "تيشيرت قطن فاخر #56"
    final codeMatch = _trailingCodeRegex.firstMatch(key);
    if (codeMatch != null) {
      final base = key.substring(0, codeMatch.start).trim();
      final suffix = codeMatch.group(1)!;
      final baseHit = _lookupGlossary(base);
      if (baseHit != null) return '$baseHit $suffix';
    }

    // Also support comma/slash separated short color/material lists e.g. "أسود، أبيض"
    if (key.contains('،') || key.contains(',')) {
      final parts = key
          .split(RegExp(r'[,،]'))
          .map((p) => p.trim())
          .where((p) => p.isNotEmpty)
          .toList();
      if (parts.length > 1 && parts.length <= 6) {
        final mapped = <String>[];
        for (final part in parts) {
          final hit = _fashionGlossary[part];
          if (hit == null) return null;
          mapped.add(hit);
        }
        return mapped.join(', ');
      }
    }

    // Clean word/phrase fallback for short Arabic fashion titles (e.g. "جاكيت جلد أسود")
    final words = key.split(' ');
    if (words.length >= 2 && words.length <= 5) {
      final translated = <String>[];
      var i = 0;
      var allMatched = true;
      while (i < words.length) {
        if (i + 1 < words.length) {
          final pairHit = _fashionGlossary['${words[i]} ${words[i + 1]}'];
          if (pairHit != null) {
            translated.add(pairHit);
            i += 2;
            continue;
          }
        }
        final word = words[i];
        final hit = _fashionGlossary[word];
        if (hit != null) {
          translated.add(hit);
        } else if (!hasArabic(word)) {
          translated.add(word);
        } else {
          allMatched = false;
          break;
        }
        i += 1;
      }
      if (allMatched && translated.isNotEmpty) {
        // Arabic puts noun first and adjectives after ("جاكيت جلد أسود") -> English flips modifiers before noun.
        if (translated.length >= 2 && _fashionGlossary.containsKey(words.first)) {
          final head = translated.first;
          final modifiers = translated.sublist(1);
          return '${modifiers.join(' ')} $head';
        }
        return translated.join(' ');
      }
    }
    return null;
  }

  static void clearCache() => _cache.clear();

  /// Curated editorial fashion, color, fabric, category, and promo glossary.
  static const Map<String, String> _fashionGlossary = {
    // --- Categories & Departments ---
    'ملابس رجالية': "Men's Clothing",
    'ملابس نسائية': "Women's Clothing",
    'ملابس أطفال': "Kids' Clothing",
    'رجالي': 'Men',
    'نسائي': 'Women',
    'أطفال': 'Kids',
    'أحذية': 'Shoes',
    'أحذية رجالية': "Men's Shoes",
    'أحذية نسائية': "Women's Shoes",
    'أحذية رياضية': 'Sneakers',
    'حقائب': 'Bags',
    'شنط': 'Bags',
    'إكسسوارات': 'Accessories',
    'اكسسوارات': 'Accessories',
    'ساعات': 'Watches',
    'نظارات': 'Sunglasses',
    'عطور': 'Perfumes',
    'ملابس رياضية': 'Sportswear',
    'ملابس داخلية': 'Underwear',
    'بيجامات': 'Pajamas',
    'ملابس بيت': 'Loungewear',
    'ملابس رسمية': 'Formal Wear',
    'ملابس شتوية': 'Winter Wear',
    'ملابس صيفية': 'Summer Wear',
    'ملابس محجبات': 'Modest Fashion',
    'أزياء محجبات': 'Modest Fashion',

    // --- Garments & Curated Product Titles ---
    'هودي قطن أوفرسايز': 'Oversized Cotton Hoodie',
    'قميص كاجوال كلاسيك': 'Classic Casual Shirt',
    'بنطلون جينز عصري': 'Modern Denim Jeans',
    'جاكيت شتوي مبطن': 'Padded Winter Jacket',
    'فستان سهرة أنيق': 'Elegant Evening Dress',
    'حقيبة ظهر عملية': 'Everyday Utility Backpack',
    'حذاء رياضي مريح': 'Comfort Running Sneakers',
    'تيشيرت قطن فاخر': 'Premium Cotton T-Shirt',
    'طقم بيجامة ناعم': 'Soft Loungewear Set',
    'معطف ترنش كلاسيك': 'Classic Trench Coat',
    'عباية مطرزة فاخرة': 'Embroidered Luxury Abaya',
    'سويت شيرت رياضي': 'Athletic Crew Sweatshirt',
    'حقيبة يد جلدية': 'Leather Top-Handle Bag',
    'ساعة يد أنيقة': 'Minimalist Dress Watch',
    'بنطلون كارغو عملي': 'Relaxed Cargo Trousers',
    'بلوزة صيفية خفيفة': 'Light Summer Blouse',
    'حقيبة ظهر': 'Backpack',
    'حقيبة يد': 'Handbag',
    'حقيبة': 'Bag',
    'ساعة يد': 'Watch',
    'حذاء رياضي': 'Running Sneakers',
    'حذاء': 'Shoes',
    'طقم بيجامة': 'Pajama Set',
    'معطف ترنش': 'Trench Coat',
    'بنطلون كارغو': 'Cargo Trousers',
    'فستان': 'Dress',
    'فساتين': 'Dresses',
    'فستان سهرة': 'Evening Dress',
    'فستان صيفي': 'Summer Dress',
    'عباية': 'Abaya',
    'عبايات': 'Abayas',
    'جلباب': 'Jilbab',
    'جلابيب': 'Jilbabs',
    'حجاب': 'Hijab',
    'شال': 'Shawl',
    'طرحة': 'Headscarf',
    'قميص': 'Shirt',
    'قمصان': 'Shirts',
    'تيشيرت': 'T-Shirt',
    'تي شيرت': 'T-Shirt',
    'بلوزة': 'Blouse',
    'بلوزات': 'Blouses',
    'توب': 'Top',
    'بولو': 'Polo Shirt',
    'كنزة': 'Sweater',
    'بلوفر': 'Pullover',
    'كارديجان': 'Cardigan',
    'هودي': 'Hoodie',
    'سويت شيرت': 'Sweatshirt',
    'جاكيت': 'Jacket',
    'جاكيتات': 'Jackets',
    'معطف': 'Coat',
    'بالطو': 'Overcoat',
    'بليزر': 'Blazer',
    'بدلة': 'Suit',
    'بدلات': 'Suits',
    'بنطلون': 'Pants',
    'بناطيل': 'Pants',
    'جينز': 'Jeans',
    'بنطلون جينز': 'Denim Jeans',
    'بنطلون قماش': 'Trousers',
    'بنطلون رياضي': 'Joggers',
    'شورت': 'Shorts',
    'تنورة': 'Skirt',
    'تنانير': 'Skirts',
    'طقم': 'Co-ord Set',
    'أطقم': 'Co-ord Sets',
    'جمبسوت': 'Jumpsuit',
    'كاب': 'Cap',
    'قبعة': 'Hat',
    'حزام': 'Belt',
    'جوارب': 'Socks',
    'شبشب': 'Slippers',
    'صندل': 'Sandals',
    'بوت': 'Boots',
    'كعب عالي': 'High Heels',

    // --- Style & Fit Adjectives ---
    'فاخر': 'Premium',
    'فاخرة': 'Luxury',
    'أنيق': 'Elegant',
    'أنيقة': 'Elegant',
    'عصري': 'Modern',
    'عصرية': 'Modern',
    'كلاسيك': 'Classic',
    'كاجوال': 'Casual',
    'أوفرسايز': 'Oversized',
    'شتوي': 'Winter',
    'شتوية': 'Winter',
    'صيفي': 'Summer',
    'صيفية': 'Summer',
    'مبطن': 'Padded',
    'مبطنة': 'Padded',
    'مريح': 'Comfort',
    'مريحة': 'Comfort',
    'ناعم': 'Soft',
    'ناعمة': 'Soft',
    'عملي': 'Utility',
    'عملية': 'Utility',
    'خفيف': 'Light',
    'خفيفة': 'Light',
    'مطرز': 'Embroidered',
    'مطرزة': 'Embroidered',
    'رياضي': 'Athletic',
    'رياضية': 'Athletic',
    'جلدي': 'Leather',
    'جلدية': 'Leather',

    // --- Fabrics & Materials ---
    'قطن': 'Cotton',
    'قطن طبيعي': '100% Natural Cotton',
    'قطن 100%': '100% Cotton',
    'كتان': 'Linen',
    'كتان طبيعي': 'Natural Linen',
    'جينز فاخر': 'Premium Denim',
    'صوف ناعم': 'Soft Wool',
    'بوليستر رياضي': 'Athletic Polyester',
    'جلد صناعي فاخر': 'Premium Faux Leather',
    'حرير': 'Silk',
    'ستان': 'Satin',
    'ساتان': 'Satin',
    'شيفون': 'Chiffon',
    'مخمل': 'Velvet',
    'صوف': 'Wool',
    'جلد': 'Leather',
    'جلد طبيعي': 'Genuine Leather',
    'جلد صناعي': 'Faux Leather',
    'بوليستر': 'Polyester',
    'فيسكوز': 'Viscose',
    'كريب': 'Crepe',
    'ليكرا': 'Lycra',
    'دنيم': 'Denim',
    'تول': 'Tulle',
    'دانتيل': 'Lace',
    'فرو': 'Fur',
    'قماش ناعم': 'Soft Fabric',
    'قماش صيفي': 'Lightweight Summer Fabric',
    'قماش شتوي': 'Warm Winter Fabric',

    // --- Colors ---
    'أسود': 'Black',
    'اسود': 'Black',
    'أبيض': 'White',
    'ابيض': 'White',
    'أحمر': 'Red',
    'احمر': 'Red',
    'أزرق': 'Blue',
    'ازرق': 'Blue',
    'كحلي': 'Navy Blue',
    'سماوي': 'Sky Blue',
    'أخضر': 'Green',
    'اخضر': 'Green',
    'زيتي': 'Olive Green',
    'زيتوني': 'Olive',
    'أصفر': 'Yellow',
    'اصفر': 'Yellow',
    'برتقالي': 'Orange',
    'زهري': 'Pink',
    'وردي': 'Rose Pink',
    'بنفسجي': 'Purple',
    'موف': 'Mauve',
    'بني': 'Brown',
    'بيج': 'Beige',
    'رملي': 'Sand',
    'كريمي': 'Cream',
    'أوف وايت': 'Off-White',
    'رمادي': 'Gray',
    'سكني': 'Light Gray',
    'فضي': 'Silver',
    'ذهبي': 'Gold',
    'عنابي': 'Burgundy',
    'خمري': 'Wine Red',
    'تركوازي': 'Turquoise',
    'متعدد الألوان': 'Multicolor',

    // --- Promo Badges & CTAs ---
    'عرض خاص': 'Special Offer',
    'وصل حديثاً': 'New Arrivals',
    'توصيل مجاني': 'Free Delivery',
    'تشكيلة الموسم': 'Season Collection',
    'عرض محدود': 'Limited Offer',
    'تسوق الآن': 'Shop Now',
    'تصفح المحل': 'Browse Shop',
    'تصفح المتجر': 'Browse Shop',
    'اكتشف المزيد': 'Discover More',
    'اطلب الآن': 'Order Now',
    'عروض المحل': 'Shop Offers',
    'بنر المتجر': 'Shop Banner',
    'بنر الإدارة': 'Platform Banner',
  };
}
