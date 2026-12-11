import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../filtering/filter_models.dart';

/// Spoken filler words stripped from natural-language voice queries so that
/// conversational phrases like "بدي قميص رجالي لونه أسود" become "قميص رجالي أسود".
const Set<String> _kSpokenStopWords = {
  'ابحث',
  'ابحثلي',
  'بدي',
  'ابغى',
  'أبغى',
  'ابي',
  'أبي',
  'اريد',
  'أريد',
  'عايز',
  'عاوز',
  'وريني',
  'فرجيني',
  'اعطيني',
  'أعطيني',
  'عطيني',
  'هات',
  'جيب',
  'دور',
  'دورلي',
  'شوف',
  'شوفلي',
  'عن',
  'على',
  'في',
  'من',
  'لو',
  'سمحت',
  'فضلك',
  'لونه',
  'لونها',
  'بلون',
  'اللون',
  'مقاسه',
  'مقاسها',
  'بمقاس',
  'مقاس',
  'يا',
  'تطبيق',
  'منتج',
  'منتجات',
  'قطعه',
  'قطعة',
  'ملابس',
  'لبس',
  // Levantine / Gulf / Egyptian conversational fillers
  'بدّي',
  'بدنا',
  'ممكن',
  'حابب',
  'حاب',
  'حابه',
  'نفسي',
  'ودي',
  'عندكم',
  'عندك',
  'فيه',
  'موجود',
  'اللي',
  'الي',
  'يكون',
  'شي',
  'اشي',
  'إشي',
  'حاجة',
  'حاجه',
  'لون',
  'لونو',
  'مقاسو',
  'قياس',
  'كمان',
  'طيب',
  'يعني',
  'هيك',
  'هاد',
  'هذا',
  'هذه',
  'هاي',
  'لي',
  'بليز',
  'some',
  'any',
  'get',
  'search',
  'find',
  'show',
  'me',
  'for',
  'i',
  'want',
  'need',
  'looking',
  'please',
  'with',
  'color',
  'size',
  'a',
  'an',
  'the',
};

/// Normalizes common spoken dialect fashion terms into standard catalog terms.
const Map<String, String> _kSpokenSynonyms = {
  'تيشرت': 'تيشيرت',
  'تيرشيرت': 'تيشيرت',
  'تشيرت': 'تيشيرت',
  't-shirt': 'تيشيرت',
  'جكيت': 'جاكيت',
  'جاكت': 'جاكيت',
  'بنطال': 'بنطلون',
  'بناطيل': 'بنطلون',
  'شوز': 'حذاء',
  'جزمه': 'حذاء',
  'كوتشي': 'حذاء',
  'سنيكرز': 'حذاء',
  'بوت': 'حذاء',
  'شنطه': 'حقيبة',
  'عبايه': 'عباية',
  'بلوزه': 'بلوزة',
  'تنوره': 'تنورة',
  'بيجامه': 'بيجامة',
  'درزن': '',
  'كحلى': 'كحلي',
  'بيجي': 'بيج',
  'روز': 'وردي',
  'زهري': 'وردي',
  'بمبي': 'وردي',
  'بينك': 'وردي',
  'رمادى': 'رمادي',
  'رصاصي': 'رمادي',
  'سكني': 'رمادي',
  'تحت ال': 'تحت',
  'فوق ال': 'فوق',
};

final Set<String> _kNormalizedStopWords = _kSpokenStopWords
    .map(normalizeSearchText)
    .where((s) => s.isNotEmpty)
    .toSet();

/// Fashion domain bias phrases supplied to platform speech recognizers.
const List<String> _kVoiceContextualPhrases = [
  'هودي',
  'سويت شيرت',
  'تيشيرت',
  'قميص',
  'بنطلون',
  'جينز',
  'فستان',
  'عباية',
  'جاكيت',
  'بلوفر',
  'حذاء',
  'حقيبة',
  'طقم',
  'بيجامة',
  'أوفر سايز',
  'أسود',
  'أبيض',
  'أزرق',
  'كحلي',
  'أحمر',
  'بيج',
  'رمادي',
  'وردي',
  'زيتوني',
  'رجالي',
  'نسائي',
  'أطفال',
  'شيكل',
  'أقل من',
  'XS',
  'S',
  'M',
  'L',
  'XL',
  'XXL',
];

/// Cleans a raw spoken transcript into crisp, high-accuracy search keywords
/// while preserving product names, colors, sizes, shop names, and numbers.
String cleanVoiceSearchQuery(String rawTranscript) {
  var cleaned = rawTranscript
      .replaceAll('تي شيرت', 'تيشيرت')
      .replaceAll('تي شرت', 'تيشيرت')
      .replaceAll('أوف وايت', 'بيج')
      .replaceAll('اوف وايت', 'بيج')
      .replaceAll('إكس إكس إل', 'XXL')
      .replaceAll('دبل إكس لارج', 'XXL')
      .replaceAll('دبل إكس', 'XXL')
      .replaceAll('إكس لارج', 'XL')
      .replaceAll('اكس لارج', 'XL')
      .replaceAll('إكس سمول', 'XS')
      .replaceAll('اكس سمول', 'XS')
      .replaceAllMapped(
        RegExp(
          r'(^|\s)(تحت|فوق|اقل من|أقل من|اكثر من|أكثر من|ارخص من|أرخص من|اعلى من|أعلى من|بحدود|لحد|من)\s+ال\s*(\d+)',
        ),
        (m) => '${m[1]}${m[2]} ${m[3]}',
      )
      .replaceAll(RegExp(r'[،,.؟?!؛:"«»()\[\]{}\-_]'), ' ')
      .trim();
  if (cleaned.isEmpty) return '';

  final words = cleaned
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .toList();

  final kept = <String>[];
  String? prevNorm;
  for (final word in words) {
    final norm = normalizeSearchText(word);
    if (norm.isEmpty) continue;
    if (_kSpokenStopWords.contains(word.toLowerCase()) ||
        _kNormalizedStopWords.contains(norm)) {
      continue;
    }
    final mapped =
        _kSpokenSynonyms[word.toLowerCase()] ?? _kSpokenSynonyms[norm] ?? word;
    if (mapped.isEmpty) continue;
    final mappedNorm = normalizeSearchText(mapped);
    if (mappedNorm == prevNorm) continue; // drop STT stutter repetitions
    prevNorm = mappedNorm;
    kept.add(mapped);
  }

  if (kept.isEmpty) return cleaned;
  return kept.join(' ');
}

/// Detects whether text is predominantly Arabic (`true`) or Latin/English (`false`).
bool isArabicSpeech(String text) {
  if (text.isEmpty) return true;
  final arabicMatches = RegExp(r'[\u0600-\u06FF]').allMatches(text).length;
  final latinMatches = RegExp(r'[a-zA-Z]').allMatches(text).length;
  return arabicMatches >= latinMatches;
}

/// Picks the most catalog-relevant transcript among the recognizer's
/// alternatives: confidence plus a bonus for every recognized fashion term
/// (colors, sizes, garments, materials) and price number.
String pickBestVoiceTranscript(List<({String text, double confidence})> options) {
  if (options.isEmpty) return '';
  var bestText = options.first.text;
  var bestScore = double.negativeInfinity;
  for (var i = 0; i < options.length; i++) {
    final option = options[i];
    final cleaned = cleanVoiceSearchQuery(option.text);
    if (cleaned.trim().isEmpty) continue;
    var known = 0;
    for (final word in normalizeSearchText(cleaned).split(' ')) {
      if (word.isEmpty) continue;
      if (isKnownSearchTerm(word) || RegExp(r'^\d+$').hasMatch(word)) known++;
    }
    final confidence = option.confidence > 0 ? option.confidence : 0.5;
    // Slight preference for the recognizer's own ranking order.
    final score = confidence + known * 0.25 - i * 0.02;
    if (score > bestScore) {
      bestScore = score;
      bestText = option.text;
    }
  }
  return bestText;
}

enum VoiceSearchLocaleMode { arabic, english }

/// Structured search intent parsed from a natural spoken query like
/// "بدي فستان أحمر مقاس لارج أقل من 200 شيكل".
class VoiceSearchIntent {
  const VoiceSearchIntent({
    required this.rawTranscript,
    required this.query,
    this.color,
    this.size,
    this.minPrice,
    this.maxPrice,
    this.inStockOnly,
    this.sort,
  });

  final String rawTranscript;
  final String query;
  final String? color;
  final String? size;
  final double? minPrice;
  final double? maxPrice;
  final bool? inStockOnly;
  final ProductSortOption? sort;

  bool get hasStructuredFilters =>
      color != null ||
      size != null ||
      minPrice != null ||
      maxPrice != null ||
      inStockOnly == true ||
      sort != null;

  bool get isEmpty => query.trim().isEmpty && !hasStructuredFilters;

  /// Builds a search text query keeping any structured tokens that the target
  /// screen cannot represent as separate filter fields.
  String buildQueryText({
    bool includeColor = false,
    bool includeSize = false,
  }) {
    final parts = <String>[
      if (query.trim().isNotEmpty) query.trim(),
      if (includeColor && color != null) color!,
      if (includeSize && size != null) size!,
    ];
    final combined = parts.join(' ').trim();
    return combined.isNotEmpty ? combined : rawTranscript;
  }

  /// Compact badges displayed inside the live voice bubble so users can see
  /// what filters were understood while speaking.
  List<String> get previewBadges {
    final chips = <String>[];
    if (color != null) chips.add(color!);
    if (size != null) chips.add(size!);
    if (minPrice != null && maxPrice != null) {
      chips.add(
        '${minPrice!.toStringAsFixed(0)} - ${maxPrice!.toStringAsFixed(0)} ₪',
      );
    } else if (maxPrice != null) {
      chips.add('≤ ${maxPrice!.toStringAsFixed(0)} ₪');
    } else if (minPrice != null) {
      chips.add('≥ ${minPrice!.toStringAsFixed(0)} ₪');
    }
    if (inStockOnly == true) chips.add('متوفر');
    if (sort != null) chips.add(sort!.labelAr);
    return chips;
  }

  /// Applies this spoken intent to a customer [ProductFilter].
  ProductFilter applyToProductFilter(ProductFilter current) {
    final trimmedQuery = query.trim();
    return current.copyWith(
      search: trimmedQuery.isNotEmpty ? trimmedQuery : null,
      clearSearch: trimmedQuery.isEmpty,
      color: color,
      size: size,
      minPrice: minPrice,
      maxPrice: maxPrice,
      inStockOnly: inStockOnly == true ? true : null,
      sort: sort,
    );
  }

  /// Applies this spoken intent to a shop [ShopProductFilterState].
  ShopProductFilterState applyToShopFilter(ShopProductFilterState current) {
    final searchText = buildQueryText(includeColor: true, includeSize: true);
    return current.copyWith(
      search: searchText,
      minPrice: minPrice,
      maxPrice: maxPrice,
      stockFilter: inStockOnly == true ? StockFilter.inStock : null,
      sort: sort,
    );
  }

  /// Applies this spoken intent to an admin [AdminProductFilterState].
  AdminProductFilterState applyToAdminFilter(AdminProductFilterState current) {
    final searchText = buildQueryText(includeColor: true, includeSize: true);
    return current.copyWith(
      search: searchText,
      minPrice: minPrice,
      maxPrice: maxPrice,
      sort: sort,
    );
  }
}

const Map<String, String> _kVoiceColorAliases = {
  'اسود': 'أسود',
  'سودا': 'أسود',
  'سوداء': 'أسود',
  'black': 'أسود',
  'ابيض': 'أبيض',
  'بيضا': 'أبيض',
  'بيضاء': 'أبيض',
  'white': 'أبيض',
  'احمر': 'أحمر',
  'حمرا': 'أحمر',
  'حمراء': 'أحمر',
  'red': 'أحمر',
  'ازرق': 'أزرق',
  'زرقا': 'أزرق',
  'زرقاء': 'أزرق',
  'blue': 'أزرق',
  'كحلي': 'كحلي',
  'كحليه': 'كحلي',
  'navy': 'كحلي',
  'اخضر': 'أخضر',
  'خضرا': 'أخضر',
  'خضراء': 'أخضر',
  'green': 'أخضر',
  'زيتوني': 'زيتوني',
  'زيتي': 'زيتوني',
  'olive': 'زيتوني',
  'اصفر': 'أصفر',
  'صفرا': 'أصفر',
  'yellow': 'أصفر',
  'برتقالي': 'برتقالي',
  'اورنج': 'برتقالي',
  'orange': 'برتقالي',
  'وردي': 'وردي',
  'زهري': 'وردي',
  'بمبي': 'وردي',
  'بينك': 'وردي',
  'pink': 'وردي',
  'بنفسجي': 'بنفسجي',
  'موف': 'بنفسجي',
  'purple': 'بنفسجي',
  'بني': 'بني',
  'بنيه': 'بني',
  'brown': 'بني',
  'بيج': 'بيج',
  'بيجي': 'بيج',
  'كريمي': 'بيج',
  'beige': 'بيج',
  'رمادي': 'رمادي',
  'رصاصي': 'رمادي',
  'سكني': 'رمادي',
  'gray': 'رمادي',
  'grey': 'رمادي',
  'ذهبي': 'ذهبي',
  'gold': 'ذهبي',
  'فضي': 'فضي',
  'silver': 'فضي',
};

const Map<String, String> _kVoiceSizeAliases = {
  'xs': 'XS',
  'اكس سمول': 'XS',
  's': 'S',
  'سمول': 'S',
  'صغير': 'S',
  'small': 'S',
  'm': 'M',
  'ميديم': 'M',
  'ميديوم': 'M',
  'وسط': 'M',
  'متوسط': 'M',
  'medium': 'M',
  'l': 'L',
  'لارج': 'L',
  'كبير': 'L',
  'large': 'L',
  'xl': 'XL',
  'اكس لارج': 'XL',
  'xxl': 'XXL',
  '2xl': 'XXL',
  'دبل اكس': 'XXL',
  'xxxl': 'XXXL',
  '3xl': 'XXXL',
};

String _normalizeSpokenNumbers(String input) {
  const arabicDigits = '٠١٢٣٤٥٦٧٨٩';
  var out = input;
  for (var i = 0; i < arabicDigits.length; i++) {
    out = out.replaceAll(arabicDigits[i], '$i');
  }
  const spokenNums = <String, String>{
    'مية وخمسين': '150',
    'مئة وخمسين': '150',
    'مائة وخمسين': '150',
    'ميتين وخمسين': '250',
    'مئتين وخمسين': '250',
    'ثلاثمية': '300',
    'ثلاثمئة': '300',
    'تلاتمية': '300',
    'تلت مية': '300',
    'أربعمية': '400',
    'اربعمية': '400',
    'خمسمية': '500',
    'خمسمئة': '500',
    'ميتين': '200',
    'مئتين': '200',
    'مية': '100',
    'مئة': '100',
    'مائة': '100',
    'تسعين': '90',
    'ثمانين': '80',
    'سبعين': '70',
    'ستين': '60',
    'خمسين': '50',
    'أربعين': '40',
    'اربعين': '40',
    'ثلاثين': '30',
    'تلاتين': '30',
    'عشرين': '20',
  };
  for (final entry in spokenNums.entries) {
    out = out.replaceAll(entry.key, entry.value);
  }
  return out;
}

/// Parses a spoken query into clean keywords plus structured catalog filters
/// (color, size, min/max price, availability, and sort order).
VoiceSearchIntent parseVoiceSearchIntent(String rawTranscript) {
  final normalizedNums = _normalizeSpokenNumbers(rawTranscript);
  var working = normalizedNums
      .replaceAll('تي شيرت', 'تيشيرت')
      .replaceAll('تي شرت', 'تيشيرت')
      .replaceAll('أوف وايت', 'بيج')
      .replaceAll('اوف وايت', 'بيج')
      .replaceAll('إكس إكس إل', 'XXL')
      .replaceAll('اكس اكس ال', 'XXL')
      .replaceAll('دبل إكس لارج', 'XXL')
      .replaceAll('دبل اكس لارج', 'XXL')
      .replaceAll('دبل إكس', 'XXL')
      .replaceAll('دبل اكس', 'XXL')
      .replaceAll('إكس لارج', 'XL')
      .replaceAll('اكس لارج', 'XL')
      .replaceAll('إكس سمول', 'XS')
      .replaceAll('اكس سمول', 'XS')
      .replaceAll(RegExp(r'[،,.؟?!؛:"«»()\[\]{}\-_]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  if (working.isEmpty) {
    return const VoiceSearchIntent(rawTranscript: '', query: '');
  }

  double? minPrice;
  double? maxPrice;
  bool? inStockOnly;
  ProductSortOption? sort;
  String? size;
  String? color;

  // 1) Extract price ranges first (e.g., "بين 50 و 150", "من 100 الى 250")
  final betweenRegex = RegExp(
    r'(?:بين|من|between|from)\s*(?:ال\s*)?(\d+(?:\.\d+)?)\s*(?:و|إلى|الى|ل|لحد|حتى|and|to|-)\s*(?:ال\s*)?(\d+(?:\.\d+)?)\s*(?:شيكل|شواكل|شاقل|دولار|nis|ils|\$)?',
    caseSensitive: false,
  );
  final betweenMatch = betweenRegex.firstMatch(working);
  if (betweenMatch != null) {
    final a = double.tryParse(betweenMatch.group(1) ?? '');
    final b = double.tryParse(betweenMatch.group(2) ?? '');
    if (a != null && b != null) {
      minPrice = a <= b ? a : b;
      maxPrice = a <= b ? b : a;
      working = working.replaceRange(betweenMatch.start, betweenMatch.end, ' ');
    }
  }

  // 2) Max price (e.g., "أقل من 200 شيكل", "تحت ال 150", "under 100")
  final maxPriceRegex = RegExp(
    r'(?:أقل من|اقل من|تحت|أرخص من|ارخص من|بحدود|لحد|حتى|حد أقصى|حد اقصى|under|below|less than|max)\s*(?:ال\s*)?(\d+(?:\.\d+)?)\s*(?:شيكل|شواكل|شاقل|دولار|nis|ils|\$)?',
    caseSensitive: false,
  );
  final maxMatch = maxPriceRegex.firstMatch(working);
  if (maxMatch != null && maxPrice == null) {
    maxPrice = double.tryParse(maxMatch.group(1) ?? '');
    working = working.replaceRange(maxMatch.start, maxMatch.end, ' ');
  }

  // 3) Min price (e.g., "أكثر من 100", "فوق 150", "over 80")
  final minPriceRegex = RegExp(
    r'(?:أكثر من|اكثر من|فوق|أعلى من|اعلى من|أغلى من|اغلى من|above|over|more than|min)\s*(?:ال\s*)?(\d+(?:\.\d+)?)\s*(?:شيكل|شواكل|شاقل|دولار|nis|ils|\$)?',
    caseSensitive: false,
  );
  final minMatch = minPriceRegex.firstMatch(working);
  if (minMatch != null && minPrice == null) {
    minPrice = double.tryParse(minMatch.group(1) ?? '');
    working = working.replaceRange(minMatch.start, minMatch.end, ' ');
  }

  // 4) Numeric size preceded by size keyword (e.g., "مقاس 42", "size 38")
  final numericSizeRegex = RegExp(
    r'(?:مقاس|قياس|نمرة|نمره|size)\s*(\d{2})',
    caseSensitive: false,
  );
  final numSizeMatch = numericSizeRegex.firstMatch(working);
  if (numSizeMatch != null) {
    size = numSizeMatch.group(1);
    working = working.replaceRange(numSizeMatch.start, numSizeMatch.end, ' ');
  }

  // 5) Sort & availability intent phrases
  if (RegExp(
    r'(?:أعلى تقييم|اعلى تقييم|الأعلى تقييماً|الأعلى تقييما|أفضل تقييم|افضل تقييم|top rated|best rated)',
    caseSensitive: false,
  ).hasMatch(working)) {
    sort = ProductSortOption.topRated;
    working = working.replaceAll(
      RegExp(
        r'(?:أعلى تقييم|اعلى تقييم|الأعلى تقييماً|الأعلى تقييما|أفضل تقييم|افضل تقييم|top rated|best rated)',
        caseSensitive: false,
      ),
      ' ',
    );
  } else if (RegExp(
    r'(?:الأرخص|الارخص|أرخص|ارخص|رخيص|رخيصة|رخيصه|cheapest|lowest price)',
    caseSensitive: false,
  ).hasMatch(working)) {
    sort = ProductSortOption.priceAsc;
    working = working.replaceAll(
      RegExp(
        r'(?:الأرخص|الارخص|أرخص|ارخص|رخيص|رخيصة|رخيصه|cheapest|lowest price)',
        caseSensitive: false,
      ),
      ' ',
    );
  } else if (RegExp(
    r'(?:الأغلى|الاغلى|أغلى|اغلى|most expensive|highest price)',
    caseSensitive: false,
  ).hasMatch(working)) {
    sort = ProductSortOption.priceDesc;
    working = working.replaceAll(
      RegExp(
        r'(?:الأغلى|الاغلى|أغلى|اغلى|most expensive|highest price)',
        caseSensitive: false,
      ),
      ' ',
    );
  } else if (RegExp(
    r'(?:الأحدث|الاحدث|أحدث|احدث|وصل حديثا|وصل حديثاً|newest|latest)',
    caseSensitive: false,
  ).hasMatch(working)) {
    sort = ProductSortOption.newest;
    working = working.replaceAll(
      RegExp(
        r'(?:الأحدث|الاحدث|أحدث|احدث|وصل حديثا|وصل حديثاً|newest|latest)',
        caseSensitive: false,
      ),
      ' ',
    );
  }

  if (RegExp(r'(?:متوفر فقط|المتوفر فقط|متوفر|متوفره|متوفرة|in stock|available only)', caseSensitive: false)
      .hasMatch(working)) {
    inStockOnly = true;
    working = working.replaceAll(
      RegExp(r'(?:متوفر فقط|المتوفر فقط|متوفر|متوفره|متوفرة|in stock|available only)', caseSensitive: false),
      ' ',
    );
  }

  // Strip stray currency words after price extraction
  working = working.replaceAll(
    RegExp(r'(?:^|\s)(?:شيكل|شواكل|شاقل|بسعر|سعره|سعرها|سعر)(?=\s|$)', caseSensitive: false),
    ' ',
  );

  // 6) Token pass: extract color & letter size while keeping clean product keywords
  final cleanedWords = cleanVoiceSearchQuery(working)
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .toList();

  final queryWords = <String>[];
  for (final word in cleanedWords) {
    final lower = word.toLowerCase();
    final norm = normalizeSearchText(word);

    final matchedSize = _kVoiceSizeAliases[lower] ?? _kVoiceSizeAliases[norm];
    if (matchedSize != null && size == null) {
      size = matchedSize;
      continue;
    }

    final matchedColor = _kVoiceColorAliases[lower] ?? _kVoiceColorAliases[norm];
    if (matchedColor != null && color == null) {
      color = matchedColor;
      continue;
    }

    queryWords.add(word);
  }

  return VoiceSearchIntent(
    rawTranscript: cleanVoiceSearchQuery(normalizedNums),
    query: queryWords.join(' ').trim(),
    color: color,
    size: size,
    minPrice: minPrice,
    maxPrice: maxPrice,
    inStockOnly: inStockOnly,
    sort: sort,
  );
}

class VoiceSearchService {
  VoiceSearchService._();

  static final VoiceSearchService instance = VoiceSearchService._();
  static const String _localePrefsKey = 'voice_search_locale_mode_v1';

  final SpeechToText _speech = SpeechToText();
  bool _initialized = false;
  bool _localeLoaded = false;
  List<LocaleName> _cachedLocales = const [];
  String? _systemLocaleId;
  void Function(String status)? _activeOnStatus;
  void Function(String errorMsg)? _activeOnError;

  final ValueNotifier<bool> isListeningNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<VoiceSearchLocaleMode> localeModeNotifier =
      ValueNotifier<VoiceSearchLocaleMode>(VoiceSearchLocaleMode.arabic);

  bool get isListening => _speech.isListening;
  VoiceSearchLocaleMode get localeMode => localeModeNotifier.value;

  Future<void> _ensureLocaleLoaded() async {
    if (_localeLoaded) return;
    _localeLoaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_localePrefsKey);
      if (saved == 'english') {
        localeModeNotifier.value = VoiceSearchLocaleMode.english;
      }
    } catch (_) {}
  }

  Future<void> setLocaleMode(VoiceSearchLocaleMode mode) async {
    localeModeNotifier.value = mode;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_localePrefsKey, mode.name);
    } catch (_) {}
  }

  Future<bool> initialize({
    void Function(String status)? onStatus,
    void Function(String errorMsg)? onError,
  }) async {
    await _ensureLocaleLoaded();
    if (onStatus != null) _activeOnStatus = onStatus;
    if (onError != null) _activeOnError = onError;

    try {
      if (!_initialized) {
        _initialized = await _speech.initialize(
          onStatus: (status) {
            isListeningNotifier.value = _speech.isListening;
            _activeOnStatus?.call(status);
          },
          onError: (err) {
            isListeningNotifier.value = false;
            _activeOnError?.call(err.errorMsg);
          },
          debugLogging: false,
        );
        if (_initialized) {
          try {
            _cachedLocales = await _speech.locales();
            final sys = await _speech.systemLocale();
            _systemLocaleId = sys?.localeId;
          } catch (_) {}
        }
      }
      return _initialized;
    } catch (e) {
      isListeningNotifier.value = false;
      debugPrint('[VoiceSearchService] Failed to initialize SpeechToText: $e');
      return false;
    }
  }

  String _resolveLocaleId(VoiceSearchLocaleMode mode) {
    final sys = _systemLocaleId;
    if (mode == VoiceSearchLocaleMode.english) {
      if (sys != null && sys.toLowerCase().startsWith('en')) {
        return sys;
      }
      for (final loc in _cachedLocales) {
        final id = loc.localeId.toLowerCase();
        if (id == 'en_us' || id == 'en-us' || id == 'en_gb' || id == 'en-gb') {
          return loc.localeId;
        }
      }
      for (final loc in _cachedLocales) {
        if (loc.localeId.toLowerCase().startsWith('en')) {
          return loc.localeId;
        }
      }
      return 'en_US';
    }

    if (sys != null && sys.toLowerCase().startsWith('ar')) {
      return sys;
    }
    for (final loc in _cachedLocales) {
      final id = loc.localeId.toLowerCase();
      if (id == 'ar_ps' ||
          id == 'ar-ps' ||
          id == 'ar_jo' ||
          id == 'ar-jo' ||
          id == 'ar_sa' ||
          id == 'ar-sa' ||
          id == 'ar_eg' ||
          id == 'ar-eg' ||
          id == 'ar_ae' ||
          id == 'ar-ae') {
        return loc.localeId;
      }
    }
    for (final loc in _cachedLocales) {
      if (loc.localeId.toLowerCase().startsWith('ar')) {
        return loc.localeId;
      }
    }
    return 'ar_SA';
  }

  Future<void> startListening({
    required void Function(String recognizedText, bool isFinal) onResult,
    void Function(double soundLevel)? onSoundLevelChange,
    void Function(String status)? onStatus,
    void Function(String errorMsg)? onError,
    VoiceSearchLocaleMode? mode,
    bool conversational = false,
  }) async {
    _activeOnStatus = onStatus;
    _activeOnError = onError;

    final ok = await initialize(onStatus: onStatus, onError: onError);
    if (!ok) {
      throw StateError('خدمة التعرف الصوتي غير متوفرة على هذا الجهاز');
    }

    if (_speech.isListening) {
      await _speech.stop();
    }

    final resolvedMode = mode ?? localeModeNotifier.value;
    final resolvedLocale = _resolveLocaleId(resolvedMode);
    isListeningNotifier.value = true;

    await _speech.listen(
      listenOptions: SpeechListenOptions(
        localeId: resolvedLocale,
        listenFor: Duration(seconds: conversational ? 60 : 25),
        pauseFor: Duration(milliseconds: conversational ? 3500 : 2200),
        partialResults: true,
        cancelOnError: false,
        listenMode: conversational ? ListenMode.dictation : ListenMode.search,
        contextualPhrases: conversational ? const [] : _kVoiceContextualPhrases,
      ),
      onSoundLevelChange: onSoundLevelChange,
      onResult: (SpeechRecognitionResult result) {
        final raw = !conversational && result.finalResult && result.alternates.length > 1
            ? pickBestVoiceTranscript([
                for (final alt in result.alternates)
                  (text: alt.recognizedWords.trim(), confidence: alt.confidence),
              ]).trim()
            : result.recognizedWords.trim();
        if (result.finalResult) {
          isListeningNotifier.value = false;
        }
        onResult(raw, result.finalResult);
      },
    );
  }

  Future<void> stopListening() async {
    isListeningNotifier.value = false;
    _activeOnStatus = null;
    _activeOnError = null;
    if (_speech.isListening) {
      await _speech.stop();
    }
  }

  Future<void> cancelListening() async {
    isListeningNotifier.value = false;
    _activeOnStatus = null;
    _activeOnError = null;
    if (_speech.isListening) {
      await _speech.cancel();
    }
  }
}
