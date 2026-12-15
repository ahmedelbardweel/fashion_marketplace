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
        colors.isEmpty &&
        !RegExp(
          r'(?:^| )(?:ال)?(?:ملابس|لبس|اواعي|clothes|clothing)(?: |$)',
        ).hasMatch(text)) {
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

  static const _traitWords = {
    'spring': r'ربيعي?[ةه]?|spring',
    'autumn': r'خريفي?[ةه]?|autumn|fall',
    'travel': r'سفر|travel',
    'home': r'منزل|بيت|منزلي[ةه]?|home',
    'everyday': r'يومي[ةه]?|everyday',
    'smart': r'شبه رسمي[ةه]?|smart casual',
    'formal': r'رسمي[ةه]?|formal',
    'casual': r'كاجوال|casual',
    'sporty': r'رياضي[ةه]?|sporty',
    'classic': r'كلاسيكي?[ةه]?|classic',
    'modern': r'عصري[ةه]?|modern',
    'street': r'ستريت وير|streetwear',
    'modest': r'محتشم[ةه]?|modest',
    'light': r'خفيف[ةه]?|lightweight',
    'medium': r'متوسط الوزن|midweight',
    'heavy': r'ثقيل[ةه]?|heavyweight',
    'oversized': r'[اأ]وفر ?سايز|oversized',
    'relaxed': r'واسع[ةه]?|relaxed fit',
    'slim': r'ضيق[ةه]?|slim fit',
    'regular': r'قص[ةه] عادي[ةه]|regular fit',
    'women': r'نسائي[ةه]?|نساء|women',
    'men': r'رجالي?[ةه]?|men',
    'kids': r'[اأ]طفال|kids',
    'rain':
        r'مقاوم[ةه]? (?:للماء|للمي|للمطر)|ضد الماء|waterproof|water resistant',
    'lined': r'مبطن[ةه]?|lined',
    'breathable': r'قابل[ةه]? للتهوي[ةه]|breathable',
    'stretch': r'مرن[ةه]?|stretch',
    'warm': r'يدفي|يدفيني|thermal',
    'cool': r'مناسب[ةه]? للحر|hot weather',
  };
  static final _traitPattern = RegExp(
    r'(?:^|\s)(?:لل|بال|عال|ال|ل|ع)?(?:' +
        _traitWords.entries.map((e) => '(?<${e.key}>${e.value})').join('|') +
        r')(?=\s|$)',
  );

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
    final traits = <String>{};
    final stripped = plain.replaceAllMapped(_traitPattern, (match) {
      final m = match as RegExpMatch;
      traits.add(
        _traitWords.keys.firstWhere((key) => m.namedGroup(key) != null),
      );
      return ' ';
    });
    if ((removeLimit ||
            sortPrice ||
            cold ||
            hot ||
            browse ||
            traits.isNotEmpty) &&
        !(cold && hot) &&
        !RegExp(
          r'مش (?:تنس|تلغي)|لا (?:تنس|تلغي)|don.t forget',
        ).hasMatch(plain)) {
      final tokens = stripped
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
      final newCollection = cold || hot || browse || traits.isNotEmpty;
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
            if (traits.isNotEmpty) 'traits': traits.toList(),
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

  /// Instant 0ms reply for common greetings, thanks, and capability questions
  /// so the on-device 2B model does not need to spin up for casual chat.
  static String? tryQuickReply(String input, {required bool english}) {
    final cleaned = _normalizeDigits(input)
        .toLowerCase()
        .replaceAll(RegExp(r'[^\w\u0600-\u06FF\s]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (cleaned.isEmpty || cleaned.length > 48) return null;

    const greetings = {
      'مرحبا',
      'مرحباً',
      'اهلا',
      'أهلا',
      'أهلاً',
      'اهلين',
      'أهلين',
      'هلا',
      'هلو',
      'السلام عليكم',
      'سلام',
      'يسعد اوقاتك',
      'صباح الخير',
      'مساء الخير',
      'كيفك',
      'كيف الحال',
      'شو الاخبار',
      'شو الأخبار',
      'hi',
      'hello',
      'hey',
      'salam',
      'good morning',
      'good evening',
      'how are you',
    };
    if (greetings.contains(cleaned)) {
      return english
          ? 'Hey! Tell me what you’re looking for — like a jacket, shoes, color, or budget — and I’ll find the best matches for you.'
          : 'أهلاً فيك! احكيلي شو القطعة اللي بتدور عليها، أو اللون والميزانية، وبجيبلك أحلى الخيارات فوراً.';
    }

    const thanks = {
      'شكرا',
      'شكراً',
      'مشكور',
      'يسلمو',
      'يسلموا',
      'يعطيك العافية',
      'الله يعطيك العافية',
      'تمام شكرا',
      'thanks',
      'thank you',
      'thx',
    };
    if (thanks.contains(cleaned)) {
      return english
          ? 'You’re welcome! Let me know if you want to search for anything else.'
          : 'العفو، بالخدمة دايماً! لو بدك أدورلك على أي قطعة تانية احكيلي.';
    }

    const capabilities = {
      'مساعدة',
      'ساعدني',
      'شو بتقدر تعمل',
      'ايش بتعمل',
      'مين انت',
      'help',
      'what can you do',
    };
    if (capabilities.contains(cleaned)) {
      return english
          ? 'I can search products by type, color, size, brand, or budget — for example: “black hoodie under 200”. What would you like to find?'
          : 'بقدر أبحثلك عن أي قطعة حسب النوع، اللون، المقاس، الماركة أو الميزانية — مثلاً «بدي هودي أسود تحت 200». شو حابب ندوّر عليه؟';
    }
    return null;
  }

  /// Resilient extractor used as a fallback if the local LLM cannot load
  /// (low RAM) or times out on a slow device, handling garments, brands,
  /// multiple colors, sizes, budget, occasions, weather, stock, and exclusions.
  static AssistantIntent? tryLooseFallback(
    String input, {
    AssistantIntent? previous,
  }) {
    final normalized = _normalizeDigits(input)
        .toLowerCase()
        .replaceAll(RegExp(r'[^\w\u0600-\u06FF\s]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (normalized.isEmpty) return null;

    double? maxPrice;
    final budgetMatch = RegExp(
      r'(?:under|below|less than|up to|max|تحت|اقل من|أقل من|حتى|لحد|بحدود|ما يتعدى|ما تتعدى|الـ)\s*(?:ال)?(\d+(?:\.\d+)?)',
    ).firstMatch(normalized);
    if (budgetMatch != null) {
      maxPrice = double.tryParse(budgetMatch[1]!);
    }

    var style = OutfitStyle.any;
    if (RegExp(r'(?:عرس|فرح|خطوبة|حفلة|سهرة|wedding|engagement|party)').hasMatch(normalized)) {
      style = OutfitStyle.celebration;
    } else if (RegExp(r'(?:شغل|عمل|مكتب|مقابلة|رسمي|office|business|interview)').hasMatch(normalized)) {
      style = OutfitStyle.business;
    } else if (RegExp(r'(?:رياضة|نادي|جيم|تمرين|sport|gym|workout)').hasMatch(normalized)) {
      style = OutfitStyle.sport;
    } else if (RegExp(r'(?:بحر|سباحة|شاطئ|beach|swim)').hasMatch(normalized)) {
      style = OutfitStyle.beach;
    } else if (RegExp(r'(?:جامعة|جامعه|دوام|كاجوال|يومي|campus|casual)').hasMatch(normalized)) {
      style = OutfitStyle.casual;
    }

    var weather = OutfitWeather.any;
    if (RegExp(r'(?:مطر|شتوة|rain|rainy)').hasMatch(normalized)) {
      weather = OutfitWeather.rainy;
    } else if (RegExp(r'(?:شوب|نار|حار|صيف|صيفي|صيفية|summer|hot)').hasMatch(normalized)) {
      weather = OutfitWeather.hot;
    } else if (RegExp(r'(?:برد|بارد|شتا|شتاء|شتوي|شتوية|winter|cold)').hasMatch(normalized)) {
      weather = OutfitWeather.cold;
    }

    final inStock = RegExp(
      r'(?:متوفر|متوفرة|موجود|مش خالص|بالمخزون|available|in stock)',
    ).hasMatch(normalized);

    final tokens = normalized.split(' ').where((t) => t.isNotEmpty).toList();
    final terms = <String>[];
    final excluded = <String>[];
    final colors = <String>[];
    var size = '';
    var cheapest = false;
    var negating = false;

    const negationTriggers = {'مش', 'بدون', 'بلا', 'ولا', 'not', 'no', 'without'};
    const extraProducts = {
      'طقم': 'طقم',
      'قميص': 'قميص',
      'جاكيتات': 'جاكيت',
      'فساتين': 'فستان',
      'بناطيل': 'بنطلون',
      'هوديات': 'هودي',
      'تيشيرتات': 'تيشيرت',
    };

    for (var i = 0; i < tokens.length; i++) {
      final raw = tokens[i];
      if (raw == 'ما' && i + 1 < tokens.length && tokens[i + 1] == 'بدي') {
        negating = true;
        i++;
        continue;
      }
      if (negationTriggers.contains(raw)) {
        // Don't treat "مش خالص" (not sold out) or "مش غالي" as garment exclusion.
        final next = i + 1 < tokens.length ? tokens[i + 1] : '';
        if (next != 'خالص' && next != 'غالي') {
          negating = true;
        }
        continue;
      }
      if (raw == 'بدي' || raw == 'ياريت' || raw == 'يكون' || raw == 'الافضل' || raw == 'الأفضل') {
        negating = false;
        continue;
      }

      // Check two-word sizes like "اكس لارج" / "إكس لارج"
      if (size.isEmpty && i + 1 < tokens.length) {
        final pair = '${raw.replaceAll('إ', 'ا')} ${tokens[i + 1]}';
        if (_sizeMap.containsKey(pair)) {
          size = _sizeMap[pair]!;
          i++;
          continue;
        }
      }

      final token = extraProducts[raw] ?? _wordAliases[raw] ?? raw;
      if (_products.contains(token) || extraProducts.containsKey(raw)) {
        if (negating) {
          if (!excluded.contains(token)) excluded.add(token);
        } else if (!terms.contains(token)) {
          terms.add(token);
        }
      } else if (_brands.contains(token)) {
        if (!negating && !terms.contains(token)) terms.add(token);
      } else if (_colorMap.containsKey(token)) {
        final mapped = _colorMap[token]!;
        if (!negating && !colors.contains(mapped)) {
          colors.add(mapped);
        }
      } else if (size.isEmpty && _sizeMap.containsKey(token)) {
        size = _sizeMap[token]!;
      } else if (const {
        'ارخص',
        'أرخص',
        'الارخص',
        'الأرخص',
        'cheapest',
      }.contains(token)) {
        cheapest = true;
      }
    }

    if (terms.isEmpty &&
        colors.isEmpty &&
        size.isEmpty &&
        maxPrice == null &&
        style == OutfitStyle.any &&
        weather == OutfitWeather.any &&
        !cheapest) {
      return null;
    }

    // Prefer the most specific garment token (e.g. "قميص" over generic "طقم" if both present)
    final queryTerm = terms.isEmpty
        ? (previous?.query ?? '')
        : (terms.length > 1 && terms.first == 'طقم' ? terms[1] : terms.first);

    return AssistantIntent(
      query: queryTerm,
      maxPrice: maxPrice ?? previous?.maxPrice,
      color: colors.length == 1 ? colors.first : '',
      outfitColors: colors.length > 1 ? colors : const [],
      colorsOptional: colors.length > 1,
      size: size.isNotEmpty ? size : (previous?.size ?? ''),
      cheapestFirst: cheapest,
      inStock: inStock,
      style: style,
      weather: weather,
      exclude: excluded.join(','),
    );
  }
}
