import 'assistant_intent.dart';

/// Instant (<1ms) Arabic & English shopping intent parser.
/// Handles common search, filter, price, color, size, and detail follow-ups
/// immediately without waiting 20-40s for the on-device CPU LLM.
/// Returns `null` for complex/ambiguous phrasing so [LocalAssistantModel]
/// handles it as fallback.
class AssistantFastParser {
  AssistantFastParser._();

  static const _arabicDigits = '٠١٢٣٤٥٦٧٨٩';
  static const _persianDigits = '۰۱۲۳۴۵۶۷۸۹';

  static String _normalizeDigits(String input) {
    final sb = StringBuffer();
    for (final rune in input.runes) {
      final ch = String.fromCharCode(rune);
      final arIdx = _arabicDigits.indexOf(ch);
      if (arIdx != -1) {
        sb.write(arIdx);
        continue;
      }
      final faIdx = _persianDigits.indexOf(ch);
      if (faIdx != -1) {
        sb.write(faIdx);
        continue;
      }
      sb.write(ch);
    }
    return sb.toString();
  }

  static const Map<String, String> _colorMap = {
    'أسود': 'أسود', 'اسود': 'أسود', 'سوداء': 'أسود', 'سودا': 'أسود', 'black': 'أسود',
    'أبيض': 'أبيض', 'ابيض': 'أبيض', 'بيضاء': 'أبيض', 'بيضا': 'أبيض', 'white': 'أبيض',
    'أزرق': 'أزرق', 'ازرق': 'أزرق', 'زرقاء': 'أزرق', 'blue': 'أزرق',
    'أحمر': 'أحمر', 'احمر': 'أحمر', 'حمراء': 'أحمر', 'red': 'أحمر',
    'أخضر': 'أخضر', 'اخضر': 'أخضر', 'خضراء': 'أخضر', 'green': 'أخضر',
    'بيج': 'بيج', 'beige': 'بيج',
    'رمادي': 'رمادي', 'سكني': 'رمادي', 'grey': 'رمادي', 'gray': 'رمادي',
    'وردي': 'وردي', 'زهري': 'وردي', 'pink': 'وردي',
    'بني': 'بني', 'brown': 'بني',
    'كحلي': 'كحلي', 'navy': 'كحلي',
  };

  static const Map<String, String> _sizeMap = {
    'xs': 'XS', 'اكس سمول': 'XS',
    'سمول': 'S', 'صغير': 'S',
    'ميديم': 'M', 'وسط': 'M', 'medium': 'M',
    'لارج': 'L', 'كبير': 'L', 'large': 'L',
    'xl': 'XL', 'اكس لارج': 'XL',
    'xxl': 'XXL', 'دبل اكس لارج': 'XXL',
  };

  static const Map<String, String> _wordAliases = {
    'جاكت': 'جاكيت',
    'تيشرت': 'تيشيرت',
    'اديداس': 'أديداس',
    'اديدس': 'أديداس',
    'أديدس': 'أديداس',
    'نايكي': 'نايك',
    'بوات': 'بوت',
    'بوتات': 'بوت',
    'شوز': 'بوت',
    'كوتشي': 'بوت',
    'أحذية': 'حذاء',
    'احذية': 'حذاء',
    'احذيه': 'حذاء',
    'كنزة': 'هودي',
    'كنزه': 'هودي',
    'بلوزه': 'بلوزة',
    'أواعي': 'ملابس',
    'اواعي': 'ملابس',
  };

  static const Set<String> _fillerWords = {
    'بدي', 'ابدي', 'اريد', 'أريد', 'عايز', 'ابي', 'أبي', 'ابحث', 'ابحثلي',
    'دور', 'دورلي', 'دوّر', 'دوّرلي', 'جيب', 'جيبلي', 'هات', 'اعرض', 'اعرضلي',
    'وريني', 'ورجيني', 'فرجيني', 'شوفلي', 'شوف', 'هسا', 'هسّا', 'اشي', 'إشي',
    'شغلة', 'شغله', 'بشيكل', 'قديش', 'بقديش', 'بكم', 'لو', 'سمحت', 'بالله',
    'يلا', 'يعني', 'مرتب', 'مرتّب', 'حلو', 'حلوة', 'حلوه', 'كويس',
    'شو', 'ايش', 'إيش', 'في', 'فيه', 'عندكم', 'عندك', 'من', 'عن', 'على',
    'ب', 'مع', 'او', 'أو', 'و', 'شيكل', 'شواكل', 'شاقل', 'سعر', 'سعره',
    'تحت', 'اقل', 'أقل', 'فوق', 'اكثر', 'أكثر', 'اكتر', 'أكتر', 'بين',
    'الى', 'إلى', 'لحد', 'حتى', 'حدود', 'حوالي', 'مقاس', 'قياس', 'نمرة', 'نمره',
    'لون', 'لونه', 'ارخص', 'أرخص', 'الارخص', 'الأرخص', 'رخيص', 'رخيصة',
    'متوفر', 'متوفره', 'متوفرة', 'موجود', 'find', 'me', 'a', 'an', 'the',
    'show', 'search', 'for', 'under', 'below', 'over', 'above', 'shekels',
    'shekel', 'ils', 'size', 'color', 'in', 'with', 'cheapest', 'available',
    'stock', 'want', 'need', 'looking',
  };

  static AssistantIntent? tryParse(
    String rawText, {
    AssistantIntent? previous,
    required List<String> results,
    required bool hasSelection,
  }) {
    final text = _normalizeDigits(rawText).trim();
    if (text.isEmpty) return null;
    final lower = text.toLowerCase();

    // 1) Greetings / help (including Palestinian greetings)
    if (RegExp(
      r'^(مرحبا|اهلا|أهلا|اهلين|أهلين|يا هلا|السلام عليكم|هلا|هاي|صباح الخير|مساء الخير|مسا الخير|يسعد مساك|يسعد صباحك|كيفك|كيف الحال|شو الاخبار|شو الأخبار|يعطيك العافية|مساعدة|hi|hello|hey|help)[\s!؟?]*$',
      caseSensitive: false,
    ).hasMatch(lower)) {
      return const AssistantIntent(action: AssistantAction.help);
    }

    // 2) Low stock inventory query
    final asksLowStock = RegExp(
      r'(مخزون.{0,12}(قليل|ناقص|منخفض|نفد)|قليل.{0,10}مخزون|low\s*stock)',
      caseSensitive: false,
    ).hasMatch(lower);
    if (asksLowStock) {
      return const AssistantIntent(
        action: AssistantAction.search,
        lowStock: true,
      );
    }

    // 3) Details follow-up on displayed/selected products
    if (results.isNotEmpty || hasSelection) {
      int resultIndex = 0;
      if (RegExp(r'(الأول|الاول|اول واحد|first|\b1\b)').hasMatch(lower)) {
        resultIndex = 1;
      } else if (RegExp(r'(الثاني|التاني|ثاني واحد|second|\b2\b)').hasMatch(lower)) {
        resultIndex = 2;
      } else if (RegExp(r'(الثالث|التالت|ثالث واحد|third|\b3\b)').hasMatch(lower)) {
        resultIndex = 3;
      } else if (RegExp(r'(الرابع|fourth|\b4\b)').hasMatch(lower)) {
        resultIndex = 4;
      }

      String? field;
      if (RegExp(r'(كم سعر|قديش|بقديش|بكم|سعره|السعر|price|how much)').hasMatch(lower)) {
        field = 'price';
      } else if (RegExp(r'(خامت|قماش|الخامة|من شو مصنوع|material|fabric)').hasMatch(lower)) {
        field = 'material';
      } else if (RegExp(r'(مقاسات|المقاسات|القياسات|نمر|النمر|sizes)').hasMatch(lower)) {
        field = 'sizes';
      } else if (RegExp(r'(ألوان|الوان|الألوان|colors)').hasMatch(lower)) {
        field = 'colors';
      } else if (RegExp(r'(مخزون|الكمية|كم قطعة|قديش ضايل|stock)').hasMatch(lower)) {
        field = 'stock';
      } else if (RegExp(r'(وصف|تفاصيل|الوصف|description|details)').hasMatch(lower)) {
        field = 'all';
      }

      if (resultIndex > 0 || (field != null && !RegExp(r'(بدي|اريد|أريد|ابحث|find|want)').hasMatch(lower))) {
        return AssistantIntent(
          action: AssistantAction.details,
          resultIndex: resultIndex,
          field: field ?? 'all',
        );
      }
    }

    // 4) Extract prices
    double? minPrice;
    double? maxPrice;

    final rangeMatch = RegExp(
      r'(?:بين|من|between|from)\s*(\d+(?:\.\d+)?)\s*(?:و|الى|إلى|ل|to|-)\s*(\d+(?:\.\d+)?)',
      caseSensitive: false,
    ).firstMatch(lower);
    if (rangeMatch != null) {
      minPrice = double.tryParse(rangeMatch.group(1)!);
      maxPrice = double.tryParse(rangeMatch.group(2)!);
    } else {
      final maxMatch = RegExp(
        r'(?:تحت|اقل من|أقل من|لحد|حتى|ما يزيد عن|under|below|less than|max)\s*(\d+(?:\.\d+)?)',
        caseSensitive: false,
      ).firstMatch(lower);
      if (maxMatch != null) {
        maxPrice = double.tryParse(maxMatch.group(1)!);
      }
      final minMatch = RegExp(
        r'(?:فوق|اكثر من|أكثر من|اكتر من|أكتر من|من|over|above|more than|min)\s*(\d+(?:\.\d+)?)',
        caseSensitive: false,
      ).firstMatch(lower);
      if (minMatch != null) {
        minPrice = double.tryParse(minMatch.group(1)!);
      }
    }
    if (minPrice != null && maxPrice != null && minPrice > maxPrice) {
      final tmp = minPrice;
      minPrice = maxPrice;
      maxPrice = tmp;
    }

    // 5) Extract flags
    final cheapestFirst = RegExp(
      r'(ارخص|أرخص|الارخص|الأرخص|رخيص|رخيصة|cheapest|lowest price)',
      caseSensitive: false,
    ).hasMatch(lower);
    final inStock = RegExp(
      r'(متوفر|متوفره|متوفرة|موجود|in stock|available)',
      caseSensitive: false,
    ).hasMatch(lower);

    // 6) Extract color & size + clean product query
    var color = '';
    var size = '';

    // Check explicit shoe size (36..47) when accompanied by مقاس/قياس/size
    final shoeSizeMatch = RegExp(
      r'(?:مقاس|قياس|نمرة|size)\s*(3[5-9]|4[0-7]|xs|xxl|xl|[sml])\b',
      caseSensitive: false,
    ).firstMatch(lower);
    if (shoeSizeMatch != null) {
      size = shoeSizeMatch.group(1)!.toUpperCase();
    }

    final rawTokens = lower
        .replaceAll(RegExp(r'[^\p{L}\p{N}\s]', unicode: true), ' ')
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList();

    final queryTokens = <String>[];
    for (final tok in rawTokens) {
      // Skip numbers already parsed as prices or sizes
      if (RegExp(r'^\d+(?:\.\d+)?$').hasMatch(tok)) {
        final n = int.tryParse(tok);
        if (size.isEmpty && n != null && n >= 36 && n <= 47 && maxPrice != n && minPrice != n) {
          size = tok;
        }
        continue;
      }
      if (color.isEmpty && _colorMap.containsKey(tok)) {
        color = _colorMap[tok]!;
        continue;
      }
      if (size.isEmpty && _sizeMap.containsKey(tok)) {
        size = _sizeMap[tok]!;
        continue;
      }
      if (size.isEmpty && const {'s', 'm', 'l', 'xs', 'xl', 'xxl'}.contains(tok)) {
        size = tok.toUpperCase();
        continue;
      }
      if (_fillerWords.contains(tok)) continue;
      queryTokens.add(_wordAliases[tok] ?? tok);
    }

    final query = queryTokens.join(' ').trim();

    // If this looks like a pure refinement ("أرخص" or "بلون أسود") on a previous search
    if (query.isEmpty &&
        previous != null &&
        previous.action == AssistantAction.search &&
        (color.isNotEmpty ||
            size.isNotEmpty ||
            minPrice != null ||
            maxPrice != null ||
            cheapestFirst ||
            inStock)) {
      return AssistantIntent(
        action: AssistantAction.search,
        query: previous.query,
        color: color.isNotEmpty ? color : previous.color,
        size: size.isNotEmpty ? size : previous.size,
        minPrice: minPrice ?? previous.minPrice,
        maxPrice: maxPrice ?? previous.maxPrice,
        cheapestFirst: cheapestFirst || previous.cheapestFirst,
        inStock: inStock || previous.inStock,
      );
    }

    // If we extracted any meaningful search signal, return immediately (<1ms)!
    if (query.isNotEmpty ||
        color.isNotEmpty ||
        size.isNotEmpty ||
        minPrice != null ||
        maxPrice != null ||
        cheapestFirst ||
        inStock) {
      return AssistantIntent(
        action: AssistantAction.search,
        query: query,
        color: color,
        size: size,
        minPrice: minPrice,
        maxPrice: maxPrice,
        cheapestFirst: cheapestFirst,
        inStock: inStock,
      );
    }

    // Complex / unrecognized phrasing -> fall back to local Qwen3-0.6B model
    return null;
  }
}
