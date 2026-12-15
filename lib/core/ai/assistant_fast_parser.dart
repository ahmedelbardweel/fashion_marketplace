import 'assistant_intent.dart';

/// Only fully recognized product requests can bypass the local model.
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
    'أسود': 'أسود',
    'اسود': 'أسود',
    'سوداء': 'أسود',
    'سودا': 'أسود',
    'black': 'أسود',
    'أبيض': 'أبيض',
    'ابيض': 'أبيض',
    'بيضاء': 'أبيض',
    'بيضا': 'أبيض',
    'white': 'أبيض',
    'أزرق': 'أزرق',
    'ازرق': 'أزرق',
    'زرقاء': 'أزرق',
    'blue': 'أزرق',
    'أحمر': 'أحمر',
    'احمر': 'أحمر',
    'حمراء': 'أحمر',
    'red': 'أحمر',
    'أخضر': 'أخضر',
    'اخضر': 'أخضر',
    'خضراء': 'أخضر',
    'green': 'أخضر',
    'بيج': 'بيج',
    'beige': 'بيج',
    'رمادي': 'رمادي',
    'سكني': 'رمادي',
    'grey': 'رمادي',
    'gray': 'رمادي',
    'وردي': 'وردي',
    'زهري': 'وردي',
    'pink': 'وردي',
    'بني': 'بني',
    'brown': 'بني',
    'كحلي': 'كحلي',
    'navy': 'كحلي',
  };

  static const Map<String, String> _sizeMap = {
    'xs': 'XS',
    'اكس سمول': 'XS',
    'سمول': 'S',
    'صغير': 'S',
    'ميديم': 'M',
    'وسط': 'M',
    'medium': 'M',
    'لارج': 'L',
    'كبير': 'L',
    'large': 'L',
    'xl': 'XL',
    'اكس لارج': 'XL',
    'xxl': 'XXL',
    'دبل اكس لارج': 'XXL',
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
    'بلوزه': 'بلوزة',
    'أواعي': 'ملابس',
    'اواعي': 'ملابس',
  };

  static const _products = {
    'shoes',
    'shoe',
    'boots',
    'sneakers',
    'sneaker',
    'shirt',
    'shirts',
    'tshirt',
    'tshirts',
    'dress',
    'dresses',
    'jeans',
    'pants',
    'trousers',
    'jacket',
    'jackets',
    'hoodie',
    'hoodies',
    'coat',
    'suit',
    'skirt',
    'bag',
    'bags',
    'sandals',
    'socks',
    'sweater',
    'حذاء',
    'بوت',
    'جزمة',
    'صندل',
    'قميص',
    'بلوزة',
    'كنزة',
    'هودي',
    'فستان',
    'فساتين',
    'جاكيت',
    'تيشيرت',
    'بدلة',
    'جينز',
    'بنطلون',
    'بناطيل',
    'تنورة',
    'شنطة',
    'حقيبة',
    'معطف',
  };
  static const _brands = {
    'nike',
    'نايك',
    'adidas',
    'أديداس',
    'puma',
    'بوما',
    'zara',
    'زارا',
    'reebok',
    'ريبوك',
  };
  static const _fillers = {
    'بدي',
    'أريد',
    'اريد',
    'دورلي',
    'ابحث',
    'اعرض',
    'اعرضلي',
    'جيبلي',
    'هات',
    'ورجيني',
    'فرجيني',
    'شوفلي',
    'عن',
    'عندكم',
    'لو',
    'سمحت',
    'لون',
    'مقاس',
    'قياس',
    'نمرة',
    'find',
    'me',
    'show',
    'please',
    'search',
    'for',
    'i',
    'want',
    'need',
    'looking',
    'the',
    'a',
    'an',
    'in',
    'size',
    'color',
    'stock',
  };

  // Resolve independent signals across a spoken request, in any order.
  // Defer competing occasions, ambiguous amounts and exclusions to the model.
  static AssistantIntent? _outfit(String input) {
    final text = input
        .replaceAll(RegExp('[أإآ]'), 'ا')
        .replaceAll(RegExp(r'[،,؟?!؛]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final styles = {
      OutfitStyle.celebration:
          r'(?:^| )(?:[بلعوف]?(?:ال)?)?(?:عرس|فرح|زفاف|خطوبة|خطوبه|سهرة|سهره|عزيمة|حفلة|wedding|engagement|gala)(?: |$)',
      OutfitStyle.business:
          r'مقابلة|مقابله|انترفيو|للمكتب|للشغل|\b(?:office|interview)\b',
      OutfitStyle.casual:
          r'للجامعة|للجامعه|عالجامعة|عالجامعه|كاجوال|\b(?:campus|casual)\b',
      OutfitStyle.sport: r'للجيم|للنادي|للتمرين|للركض|\b(?:gym|workout)\b',
      OutfitStyle.beach: r'للبحر|للسباحة|للشاطئ|\b(?:beach|swimming)\b',
    }.entries.where((e) => RegExp(e.value).hasMatch(text)).toList();
    if (styles.length != 1) return null;
    final style = styles.single.key;
    final hot = RegExp(
      r'صيف|شوب|اشوب|حرارة|الدنيا نار|الجو نار|هالايام نار|(?:^| )حر(?: |$)|\b(?:hot|summer|heat)\b',
    ).hasMatch(text);
    final cold = RegExp(
      r'شتا|شتو|برد|ساقع|دافي|\b(?:cold|winter)\b',
    ).hasMatch(text);
    final rain = RegExp(r'مطر|بتشتي|\brain(?:y)?\b').hasMatch(text);
    if (hot && cold) return null;
    final relaxed = RegExp(
      r'(?:مش|مو|بدون ما يكون|ما بدي) رسمي(?:ة)?(?: زيادة| كثير| كتير)?|سمارت كاجوال|smart casual|not too formal',
    );
    final smartCasual = style == OutfitStyle.business && relaxed.hasMatch(text);
    final constraints = (smartCasual ? text.replaceAll(relaxed, ' ') : text)
        .replaceAll(
          RegExp(r'مش حابب (?:اتجاوز|ازيد|ادفع|اطلع فوق)|ما بدي اتجاوز'),
          ' ',
        );
    if (RegExp(
      r'بدون|ما بدي|غير |الا |مش (?!حابب ادفع)|بكره اللون|فكك|بين |فوق |اكثر من|على الاقل|الثاني|التاني|الاول|للرجال|للنساء|نسائي|رجالي|اطفال|محجب|محتشم|طويل|قصير|واسع|ضيق|\b(?:not|except|without|between|over|men|women|kids|second)\b',
    ).hasMatch(constraints)) {
      return null;
    }
    final words = text.split(' ');
    final colors = <String>{};
    final types = <String>{};
    final brands = <String>{};
    for (final word in words) {
      final token = word.replaceFirst(RegExp(r'^ال'), '');
      final color = _colorMap[token];
      if (color != null) colors.add(color);
      final item = _wordAliases[token] ?? token;
      if (_products.contains(item)) types.add(item);
      if (_brands.contains(item)) brands.add(item);
    }
    if (types.length > 1 || brands.length > 1 || colors.length > 3) return null;
    final sizeMatch = RegExp(
      r'(?:مقاس|قياس|نمرة|size) +(xxl|xl|xs|[sml]|[2-4]\d|ميديم|لارج|سمول)(?: |$)',
    ).firstMatch(text);
    if (sizeMatch == null &&
        RegExp(r'مقاس|قياس|نمرة|\bsize\b').hasMatch(text)) {
      return null;
    }
    final sizeToken = sizeMatch?[1] ?? '';
    final rest = sizeMatch == null
        ? text
        : text.replaceRange(sizeMatch.start, sizeMatch.end, ' ');
    final amount = _amount(rest);
    if (amount == null &&
        RegExp(
          r'\d|شيكل|شواكل|ميزاني|اخر[يى]|ميتين|مئتين|مية|مائة|خمسين|الف |\bbudget\b',
        ).hasMatch(rest)) {
      return null;
    }
    if (amount == null &&
        !hot &&
        !cold &&
        !rain &&
        types.isEmpty &&
        colors.isEmpty) {
      return null;
    }
    return AssistantIntent(
      style: style,
      smartCasual: smartCasual,
      rainLayer: rain && (cold || hot),
      weather: hot
          ? OutfitWeather.hot
          : cold
          ? OutfitWeather.cold
          : rain
          ? OutfitWeather.rainy
          : OutfitWeather.any,
      query: [...types, ...brands].join(' '),
      size: _sizeMap[sizeToken] ?? sizeToken.toUpperCase(),
      outfitColors: colors.toList(),
      colorsOptional:
          colors.isNotEmpty &&
          RegExp(
            r'اذا في|اذا موجود|يفضل|بفضل|يا ريت|ياريت|prefer|ideally',
          ).hasMatch(text),
      maxPrice: amount,
      inStock: true,
      cheapestFirst: RegExp(r'ارخص|cheapest').hasMatch(text),
    );
  }

  static double? _amount(String text) {
    const numbers = {
      'مية': 100,
      'ميه': 100,
      'مائة': 100,
      'ميتين': 200,
      'مئتين': 200,
      'ثلاثمية': 300,
      'تلاتمية': 300,
      'اربعمية': 400,
      'خمسمية': 500,
      'ستمية': 600,
      'سبعمية': 700,
      'ثمانمية': 800,
      'تسعمية': 900,
      'عشرة': 10,
      'عشرين': 20,
      'ثلاثين': 30,
      'تلاتين': 30,
      'اربعين': 40,
      'خمسين': 50,
      'ستين': 60,
      'سبعين': 70,
      'ثمانين': 80,
      'تسعين': 90,
    };
    final pattern = numbers.keys.join('|');
    final matches = RegExp(
      '(?:^| )(?:ال)?($pattern|\\d{1,6}(?:\\.\\d{1,2})?)(?: و *($pattern))?(?= |\$|₪)',
    ).allMatches(text).toList();
    if (matches.length != 1) return null;
    final match = matches.single;
    final first = numbers[match[1]]?.toDouble() ?? double.parse(match[1]!);
    final extra = numbers[match[2]] ?? 0;
    if (extra > 0 && (extra >= 100 || first % 100 != 0)) return null;
    final before = text.substring(0, match.start).trim();
    final after = text.substring(match.end).trim();
    if (!RegExp(
          r'(?:اخري|معي|ميزانيتي|بحدود|حدود|تحت|اقل من|لحد|حتى|ما يتعدى|ما يزيد عن|under|up to|budget|below)$',
        ).hasMatch(before) &&
        !RegExp(r'^(?:شيكل|شواكل|₪|shekels?|ils)').hasMatch(after)) {
      return null;
    }
    final price = first + extra;
    if (price <= 0) return null;
    return RegExp(r'(?:تحت|اقل من|under|below)$').hasMatch(before)
        ? ((price * 100).round() - 1) / 100
        : price;
  }

  static AssistantIntent? tryParse(
    String rawText, {
    AssistantIntent? previous,
    required List<String> results,
    required bool hasSelection,
  }) {
    var text = _normalizeDigits(rawText)
        .toLowerCase()
        .trim()
        .replaceAll(RegExp(r'[\u064B-\u065Fـ]'), '')
        .replaceAll(RegExp(r'[؟?!،,]+$'), '')
        .trim()
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll('t-shirt', 'tshirt');
    if (text.isEmpty) return null;
    // Interpret independent catalog operations before trying the language model.
    // Keep context for a filter change, but start fresh for a new collection.
    final clearBudget = RegExp(
      r'(?:^|\s)(?:(?:و)?(?:ا|إ)?نس[ىاي]? (?:موضوع )?(?:الميزاني[ةه]|السعر)|(?:الغي|ألغي|الغ|احذف|شيل|طنش) (?:حد )?(?:الميزاني[ةه]|السعر)|بدون (?:حد )?(?:للسعر|ميزاني[ةه])|بغض النظر عن السعر|(?:forget|remove|ignore) (?:the |my )?(?:budget|price limit)|no budget limit)(?=\s|$)',
    );
    final ascending = RegExp(
      r'(?:^|\s)(?:من (?:ال)?[أا]رخص (?:لل|إلى ال|الى ال|ل)[أا]غلى|حسب السعر تصاعدي[ا]?|(?:from )?cheapest (?:to|first to) (?:most expensive|priciest)|(?:price )?low to high|cheapest first)(?=\s|$)',
    );
    final winter = RegExp(
      r'(?:^|\s)(?:(?:ال|لل|بال|ع)?(?:شتوي[ةه]?|شتا[ء]?|برد)|دافي[ةه]?|winter|warm)(?=\s|$)',
    );
    final summer = RegExp(
      r'(?:^|\s)(?:(?:ال|لل|بال|ع)?صيف(?:ي[ةه]?)?|summer)(?=\s|$)',
    );
    final plain = text
        .replaceAll(RegExp(r'[،,؟?!.؛]+(?=\s|$)'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final removeLimit = clearBudget.hasMatch(plain);
    final sortPrice = ascending.hasMatch(plain);
    final cold = winter.hasMatch(plain);
    final hot = summer.hasMatch(plain);
    final generic = RegExp(
      r'^(?:ال)?(?:ملابس|اواعي|أواعي|لبس|منتجات|قطع|clothing|clothes|items|products|outfits|wear)$',
    );
    final browse = plain.split(' ').any(generic.hasMatch);
    if ((removeLimit || sortPrice || cold || hot || browse) &&
        !(cold && hot) &&
        !RegExp(
          r'مش (?:تنس|تلغي)|لا (?:تنس|تلغي)|don.t forget',
        ).hasMatch(plain)) {
      final tokens = plain
          .replaceAll(clearBudget, ' ')
          .replaceAll(ascending, ' ')
          .replaceAll(RegExp(r'من (?:المتجر|المحل)'), ' ')
          .replaceAll(winter, ' ')
          .replaceAll(summer, ' ')
          .split(RegExp(r'\s+'));
      const skip = {
        'طيب',
        'طب',
        'خلص',
        'خلاص',
        'هسا',
        'هلا',
        'شو',
        'عندك',
        'في',
        'بالمتجر',
        'بالمحل',
        'بالتطبيق',
        'المتجر',
        'المحل',
        'كل',
        'لي',
        'اياها',
        'إياها',
        'إياهم',
        'اياهم',
        'رتب',
        'رتبلي',
        'رتبهم',
        'ورتبهم',
        'ورتبلي',
        'ورتب',
        'و',
        'وفرجيني',
        'وورجيني',
        'واعرضلي',
        'ووريني',
        'وبدي',
        'وباللون',
        'باللون',
        'وريني',
        'بس',
        'sort',
        'them',
        'by',
        'price',
        'store',
        'and',
        'all',
        'your',
        'now',
        'okay',
      };
      final remaining = tokens
          .where(
            (word) =>
                word.isNotEmpty &&
                !skip.contains(word) &&
                !generic.hasMatch(word) &&
                !_fillers.contains(word),
          )
          .toList();
      final newCollection = cold || hot || browse;
      if (newCollection ||
          previous != null ||
          sortPrice && remaining.isNotEmpty) {
        final normalized = remaining
            .map(
              (w) =>
                  const {
                    'المتوفرة',
                    'المتوفر',
                    'متوفره',
                    'المتوفره',
                    'موجودة',
                    'موجوده',
                  }.contains(w)
                  ? 'متوفر'
                  : w,
            )
            .join(' ');
        final base = newCollection || previous == null
            ? const AssistantIntent()
            : removeLimit
            ? AssistantIntent.fromJson({
                ...previous.toJson(),
                'minPrice': null,
                'maxPrice': null,
              })
            : previous;
        final filters = normalized.isEmpty
            ? base
            : _simpleSearch(normalized, base, false);
        if (filters != null && filters.action == AssistantAction.search) {
          return AssistantIntent.fromJson({
            ...filters.toJson(),
            if (cold) 'weather': 'cold',
            if (hot) 'weather': 'hot',
            if (newCollection) 'inStock': true,
            if (sortPrice) 'cheapestFirst': true,
          });
        }
      }
    }
    if (previous?.maxPrice != null &&
        text.contains('ميزاني') &&
        !RegExp(
          r'مش |ما بدي|لحد|الى |إلى |لتصير|تصير|بدل |بديش',
        ).hasMatch(text)) {
      final add = RegExp(r'زدت|زيد|زود|ارفع|رفعت').hasMatch(text);
      final subtract = RegExp(r'نقص|خفض|قلل').hasMatch(text);
      final delta = _amount(
        text
            .replaceAll(RegExp(r'[،,؟?!]'), ' ')
            .replaceAll(RegExp(r'الميزانية|الميزانيه'), 'ميزانيتي'),
      );
      if (add != subtract && delta != null) {
        final total = previous!.maxPrice! + (add ? delta : -delta);
        if (total > 0 && total <= 1000000) {
          return AssistantIntent.fromJson({
            ...previous.toJson(),
            'maxPrice': total,
          });
        }
      }
    }
    final outfit = _outfit(text);
    if (outfit != null) return outfit;
    if (text.length > 125) return null;
    if (RegExp(
      r'^(?:which products have low stock|شو المنتجات اللي مخزونها قليل)$',
    ).hasMatch(text)) {
      return const AssistantIntent(lowStock: true);
    }
    if (results.isNotEmpty || hasSelection) {
      final compound = RegExp(
        r'^(?:طب |طيب )?(الأول|الاول|الثاني|التاني|الثالث|التالت|الرابع|الخامس|السادس)(?: اللي (?:فرجيتني|ورجيتني|عرضته)(?: إياه| اياه)?)?[،, ]+(?:شو |ايش )?(?:خامته|قماشه|الخامة)[؟?،, ]+و?(?:في|فيه|متوفر)(?: منه)?(?: لون)? ([ء-ي]+)$',
      ).firstMatch(text);
      if (compound != null && _colorMap.containsKey(compound[2])) {
        const indices = {
          'الأول': 1,
          'الاول': 1,
          'الثاني': 2,
          'التاني': 2,
          'الثالث': 3,
          'التالت': 3,
          'الرابع': 4,
          'الخامس': 5,
          'السادس': 6,
        };
        return AssistantIntent(
          action: AssistantAction.details,
          resultIndex: indices[compound[1]]!,
          field: 'material',
          color: _colorMap[compound[2]]!,
        );
      }
      final detail = RegExp(
        r'^(?:the )?(الأول|الاول|الثاني|التاني|الثالث|التالت|الرابع|الخامس|السادس|first|second|third|fourth|fifth|sixth)(?: one)?(?: (?:في منه|فيه|متوفر|available in|in))?(?: ([a-zا-يأإآ]+))?$',
      ).firstMatch(text);
      if (detail != null) {
        const positions = {
          'الأول': 1,
          'الاول': 1,
          'الثاني': 2,
          'التاني': 2,
          'الثالث': 3,
          'التالت': 3,
          'الرابع': 4,
          'الخامس': 5,
          'السادس': 6,
          'first': 1,
          'second': 2,
          'third': 3,
          'fourth': 4,
          'fifth': 5,
          'sixth': 6,
        };
        final term = detail[2];
        if (term != null && !_colorMap.containsKey(term)) return null;
        return AssistantIntent(
          action: AssistantAction.details,
          resultIndex: positions[detail[1]]!,
          color: _colorMap[term] ?? '',
          field: term == null ? 'all' : 'colors',
        );
      }
    }
    return _simpleSearch(text, previous, hasSelection);
  }

  static AssistantIntent? _simpleSearch(
    String text,
    AssistantIntent? previous,
    bool hasSelection,
  ) {
    final budget = RegExp(
      r'(?:^|\s)(under|below|less than|up to|تحت|أقل من|اقل من|لحد|حتى|ما يتعدى)\s*(?:₪\s*)?(\d{1,6}(?:\.\d{1,2})?)(?:\s*(?:shekels?|ils|شيكل|شواكل|₪))?(?=\s|$)',
    ).firstMatch(text);
    double? max;
    if (budget != null) {
      final price = double.parse(budget[2]!);
      final inclusive = const {
        'up to',
        'حتى',
        'لحد',
        'ما يتعدى',
      }.contains(budget[1]);
      if (price == 0 && !inclusive) return null;
      max = inclusive ? price : ((price * 100).round() - 1) / 100;
      text = text.replaceRange(budget.start, budget.end, ' ').trim();
    }
    final terms = <String>[];
    var color = '', size = '';
    var cheapest = false, available = false, product = false, brand = false;
    for (final raw in text.split(' ')) {
      if (raw.isEmpty || _fillers.contains(raw)) continue;
      final token = _wordAliases[raw] ?? raw;
      if (_products.contains(token) && !product) {
        product = true;
        terms.add(token);
      } else if (_brands.contains(token) && !brand) {
        brand = true;
        terms.add(token);
      } else if (_colorMap.containsKey(token) && color.isEmpty) {
        color = _colorMap[token]!;
      } else if (size.isEmpty &&
          (_sizeMap.containsKey(token) ||
              RegExp(r'^(?:[sml]|3[5-9]|4[0-9])$').hasMatch(token))) {
        size = _sizeMap[token] ?? token.toUpperCase();
      } else if (const {
        'ارخص',
        'أرخص',
        'الارخص',
        'الأرخص',
        'cheapest',
      }.contains(token)) {
        cheapest = true;
      } else if (const {
        'متوفر',
        'متوفرة',
        'موجود',
        'available',
      }.contains(token)) {
        available = true;
      } else {
        // Never discard unknown words, negations or occasion cues.
        return null;
      }
    }
    if (terms.isEmpty) {
      if (previous == null ||
          hasSelection ||
          (max == null &&
              !cheapest &&
              !available &&
              color.isEmpty &&
              size.isEmpty)) {
        return null;
      }
      if (max != null && max < (previous.minPrice ?? 0)) return null;
      return AssistantIntent.fromJson({
        ...previous.toJson(),
        'maxPrice': ?max,
        if (color.isNotEmpty) 'color': color,
        if (color.isNotEmpty) 'outfitColors': <String>[],
        if (color.isNotEmpty) 'colorsOptional': false,
        if (size.isNotEmpty) 'size': size,
        if (cheapest) 'cheapestFirst': true,
        if (available) 'inStock': true,
      });
    }
    if (previous != null && !product && brand) return null;
    if (previous != null &&
        previous.needsRanking &&
        previous.query.isEmpty &&
        !brand &&
        !hasSelection &&
        text.split(' ').length == 1) {
      return AssistantIntent.fromJson({
        ...previous.toJson(),
        'query': terms.single,
        'maxPrice': ?max,
      });
    }
    return AssistantIntent(
      query: terms.join(' '),
      maxPrice: max,
      color: color,
      size: size,
      cheapestFirst: cheapest,
      inStock: available,
    );
  }
}
