import '../../features/customer/domain/models/customer_product.dart';
import 'assistant_intent.dart';
import 'product_traits.dart';
import 'assistant_vocabulary.dart';

/// The model chooses concepts. Only catalog text can supply matching evidence.
class OutfitSearch {
  OutfitSearch(this.intent);
  final AssistantIntent intent;

  static const _styles = {
    OutfitStyle.celebration: [
      'سهرة',
      'سهره',
      'رسمي',
      'بدلة',
      'حفلات',
      'زفاف',
      'مناسبات',
      'سموكن',
      'بليزر',
      'تكسيدو',
      'فرح',
      'عرس',
      'evening',
      'wedding',
      'formal',
      'tuxedo',
      'gown',
      'blazer',
      'suit',
    ],
    OutfitStyle.business: [
      'كارديغان',
      'كارديجان',
      'معطف',
      'cardigan',
      'overcoat',
      'رسمي',
      'مكتب',
      'بليزر',
      'قميص',
      'بدلة',
      'قماش',
      'كلاسيك',
      'office',
      'formal',
      'blazer',
      'shirt',
      'suit',
      'trousers',
    ],
    OutfitStyle.casual: [
      'كاجوال',
      'يومي',
      'جينز',
      'هودي',
      'تيشيرت',
      'سنيكر',
      'قميص',
      'casual',
      'denim',
      'jeans',
      'hoodie',
      'sneaker',
      't-shirt',
    ],
    OutfitStyle.sport: [
      'رياض',
      'تمرين',
      'جري',
      'ركض',
      'تدريب',
      'sport',
      'running',
      'gym',
      'training',
      'athletic',
    ],
    OutfitStyle.beach: [
      'شاطئ',
      'سباحة',
      'بحر',
      'مايوه',
      'swim',
      'beach',
      'surf',
    ],
  };
  static const _weather = {
    OutfitWeather.hot: [
      'صيف',
      'خفيف',
      'كتان',
      'قطن',
      'شيفون',
      'يتنفس',
      'تهوية',
      'summer',
      'lightweight',
      'linen',
      'cotton',
      'chiffon',
      'breathable',
    ],
    OutfitWeather.cold: [
      'شتو',
      'شتا',
      'معطف',
      'معاطف',
      'كنزة',
      'كنزات',
      'فليس',
      'هودي',
      'hoodie',
      'sweater',
      'overcoat',
      'parka',
      'مبطن',
      'صوف',
      'دافئ',
      'دافي',
      'فرو',
      'حراري',
      'winter',
      'warm',
      'wool',
      'fleece',
      'thermal',
    ],
    OutfitWeather.rainy: [
      'مطر',
      'مقاوم للماء',
      'ضد الماء',
      'مقاوم للمياه',
      'waterproof',
      'rain',
      'water resistant',
    ],
  };
  static const _synonyms = [
    ['فستان', 'فساتين', 'dress', 'gown'],
    ['بدلة', 'بدلات', 'بدل', 'suit', 'tuxedo'],
    ['قميص', 'قمصان', 'shirt'],
    ['بنطلون', 'بناطيل', 'بنطال', 'pants', 'trousers'],
    ['حذاء', 'احذية', 'أحذية', 'كندرة', 'بوت', 'shoe', 'boot'],
    ['جاكيت', 'جاكت', 'سترة', 'jacket'],
    ['كتان', 'linen'],
    ['صوف', 'wool'],
    ['قطن', 'cotton'],
    ['جلد', 'leather'],
    ['كعب', 'heels'],
  ];
  static String _norm(String s) =>
      AssistantVocabulary.normalize(s).replaceAll('ة', 'ه');
  static List<String> _alternatives(String term) {
    for (final group in _synonyms) {
      if (group.any((v) => _norm(v) == _norm(term))) return group;
    }
    return [term];
  }

  late final _style = _styles[intent.style] ?? const <String>[];
  late final _climate = _weather[intent.weather] ?? const <String>[];
  late final _required = intent.query
      .split(RegExp(r'\s+'))
      .where((s) => s.isNotEmpty)
      .map(_alternatives)
      .toList();
  late final _excluded = intent.exclude
      .split(RegExp('[،,]'))
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .expand(_alternatives)
      .toList();

  // Only developer-defined terms go into the PostgREST OR syntax.
  static const _occasionKeys = {
    OutfitStyle.celebration: ['wedding', 'formal'],
    OutfitStyle.business: ['work', 'smart', 'formal', 'classic'],
    OutfitStyle.casual: ['campus', 'everyday', 'casual', 'street'],
    OutfitStyle.sport: ['exercise', 'sporty'],
    OutfitStyle.beach: ['beach'],
  };
  static const _climateKeys = {
    OutfitWeather.cold: ['winter', 'warm'],
    OutfitWeather.hot: ['summer', 'cool'],
    OutfitWeather.rainy: ['rain'],
  };
  late final _occasions = _occasionKeys[intent.style] ?? const <String>[];
  late final _seasons = _climateKeys[intent.weather] ?? const <String>[];
  List<String> get retrievalTags => _occasions.isNotEmpty
      ? _occasions
      : _seasons.isNotEmpty
      ? _seasons
      : intent.traits.where(ProductTraits.labels.containsKey).toList();
  List<String> get retrievalTerms {
    if (_style.isNotEmpty) return _style;
    if (_climate.isNotEmpty) return _climate;
    return [
      for (final id in retrievalTags) ...[
        ProductTraits.label(id, false),
        ProductTraits.label(id, true),
      ],
      if (retrievalTags.contains('spring')) 'ربيع',
      if (retrievalTags.contains('autumn')) ...['خريف', 'fall'],
    ];
  }

  String _text(CustomerProduct p) => _norm(
    [
      p.name,
      p.nameEn,
      p.categoryName,
      p.categoryNameEn,
      p.description,
      p.descriptionEn,
      if (p.details['brand'] is String) p.details['brand'] as String,
      for (final key in [
        'material',
        'material_en',
        'style',
        'season',
        'occasion',
        'fabric',
      ])
        if (p.details[key] is String) p.details[key] as String,
    ].whereType<String>().join(' '),
  );

  String? _hit(String text, List<String> terms) {
    for (final term in terms) {
      final token = _norm(term);
      if (!text.contains(token)) continue;
      // Avoid 'suit' in swimsuit and 'formal' in informal.
      final matches = RegExp('[a-z]').hasMatch(token)
          ? RegExp(
              r'\b' + RegExp.escape(token) + r'(?:s|es)?\b',
            ).allMatches(text)
          : token.allMatches(text);
      for (final match in matches) {
        final prefix = text.substring(0, match.start);
        if (RegExp(
          r'(?:^|\s)(?:غير|مش|بدون|ليس|not|non|without)[ -]+$',
        ).hasMatch(prefix)) {
          continue;
        }
        return term;
      }
    }
    return null;
  }

  static String _color(String raw) {
    final value = _norm(raw);
    return const {
          'black': 'اسود',
          'سودا': 'اسود',
          'سوداء': 'اسود',
          'navy': 'كحلي',
          'navy blue': 'كحلي',
          'white': 'ابيض',
          'blue': 'ازرق',
          'red': 'احمر',
          'green': 'اخضر',
          'grey': 'رمادي',
          'gray': 'رمادي',
          'beige': 'بيج',
          'brown': 'بني',
          'pink': 'وردي',
        }[value] ??
        value;
  }

  bool _fits(ProductVariant v) =>
      v.isActive &&
      v.stock > 0 &&
      (intent.size.isEmpty || _norm(v.size) == _norm(intent.size)) &&
      (intent.color.isEmpty || _color(v.color) == _color(intent.color));

  String? matchedColor(CustomerProduct p) {
    for (final color in intent.outfitColors) {
      if (p.variants.any((v) => _fits(v) && _color(v.color) == _color(color))) {
        return color;
      }
    }
    return null;
  }

  int? _score(CustomerProduct p) {
    if (intent.minPrice != null && p.effectivePrice < intent.minPrice!) {
      return null;
    }
    if (intent.maxPrice != null && p.effectivePrice > intent.maxPrice!) {
      return null;
    }
    if (!p.variants.any(_fits)) return null;
    final colorMatch = matchedColor(p) != null;
    if (intent.outfitColors.isNotEmpty &&
        !intent.colorsOptional &&
        !colorMatch) {
      return null;
    }
    final text = _text(p);
    final tags = ProductTraits.read(p.details);
    final seasons = ProductTraits.keys('season');
    final explicitSeason = tags.any(seasons.contains);
    final explicitOccasion = tags.any(ProductTraits.keys('occasion').contains);
    final preferredStyle = explicitOccasion
        ? _occasions
              .where(ProductTraits.keys('occasion').contains)
              .any(tags.contains)
        : _occasions.any(tags.contains);
    final climateTag = _seasons.any(tags.contains);
    if (explicitSeason &&
        _seasons.isNotEmpty &&
        intent.weather != OutfitWeather.rainy &&
        !tags.contains(_seasons.first))
      return null;
    if (explicitOccasion && _occasions.isNotEmpty && !preferredStyle)
      return null;
    if (intent.traits.isNotEmpty) {
      final inferred = ProductTraits.suggest(text);
      for (final key in intent.traits) {
        if (tags.contains(key)) continue;
        final group = ProductTraits.groups.values
            .where((g) => g.$3.containsKey(key))
            .firstOrNull;
        if (group == null ||
            group.$3.keys.any(tags.contains) ||
            !inferred.contains(key))
          return null;
      }
    }
    if (_hit(text, _excluded) != null ||
        _required.any((terms) => _hit(text, terms) == null)) {
      return null;
    }
    if (!climateTag &&
        intent.weather == OutfitWeather.hot &&
        _hit(text, _weather[OutfitWeather.cold]!) != null) {
      return null;
    }
    final style = _hit(text, _style);
    final climate = _hit(text, _climate);
    if (intent.smartCasual &&
        _hit(text, const [
              'تكسيدو',
              'سموكن',
              'tuxedo',
              'بدلة رسمية',
              'formal suit',
            ]) !=
            null) {
      return null;
    }
    if (_style.isNotEmpty && !preferredStyle && style == null) return null;
    if (_climate.isNotEmpty && !climateTag && climate == null) return null;
    final name = _norm([p.name, p.nameEn].whereType<String>().join(' '));
    final material = _norm(
      [
        p.details['material'],
        p.details['material_en'],
        p.details['fabric'],
      ].whereType<String>().join(' '),
    );
    return (preferredStyle ? 10 : 0) +
        (climateTag ? 10 : 0) +
        intent.traits.where(tags.contains).length * 4 +
        (intent.smartCasual && tags.contains('smart') ? 8 : 0) +
        (intent.rainLayer &&
                (tags.contains('rain') ||
                    _hit(text, _weather[OutfitWeather.rainy]!) != null)
            ? 8
            : 0) +
        (intent.smartCasual &&
                _hit(text, const [
                      'بليزر',
                      'كارديغان',
                      'كارديجان',
                      'blazer',
                      'cardigan',
                    ]) !=
                    null
            ? 4
            : 0) +
        (colorMatch ? 12 : 0) +
        (_hit(name, _style) != null ? 4 : 0) +
        (_hit(material, _climate) != null ? 3 : 0) +
        (_hit(name, _climate) != null ? 2 : 0);
  }

  List<CustomerProduct> rank(Iterable<CustomerProduct> candidates) {
    final rows = <(CustomerProduct, int)>[];
    for (final p in candidates) {
      final score = _score(p);
      if (score != null) rows.add((p, score));
    }
    rows.sort((a, b) {
      final price = a.$1.effectivePrice.compareTo(b.$1.effectivePrice);
      if (intent.cheapestFirst && price != 0) return price;
      final relevance = b.$2.compareTo(a.$2);
      return relevance != 0 ? relevance : price;
    });
    return rows.take(6).map((r) => r.$1).toList();
  }

  String recommendation(
    List<CustomerProduct> found,
    String facts,
    bool english,
  ) {
    if (intent.style == OutfitStyle.any &&
        intent.weather != OutfitWeather.any) {
      final season = switch (intent.weather) {
        OutfitWeather.cold => english ? 'winter' : 'شتوية',
        OutfitWeather.hot => english ? 'summer' : 'صيفية',
        _ => english ? 'rain' : 'للمطر',
      };
      if (found.isEmpty) {
        return english
            ? 'I couldn’t verify any available $season items with those filters. Want to search by item name instead?'
            : 'ما لقيت قطع $season متوفّرة بهالشروط. بدك نجرّب ندوّر باسم القطعة؟';
      }
      if (intent.cheapestFirst && found.length > 1) {
        return english
            ? 'I sorted the $season matches by price, lowest first. $facts'
            : 'رتّبتلك الخيارات من الأرخص للأغلى. $facts';
      }
    }
    final warmEvent =
        intent.style == OutfitStyle.celebration &&
        intent.weather == OutfitWeather.hot;
    final winterWork =
        intent.style == OutfitStyle.business &&
        intent.weather == OutfitWeather.cold;
    final advice = winterWork
        ? (english
                  ? 'Try a collared shirt, a warm knit and tailored trousers. '
                  : 'للشغل بهالبرد، جرّب قميص مع كنزة صوف خفيفة وبنطلون قماش. ') +
              (intent.rainLayer
                  ? (english
                        ? 'Add a raincoat for the commute. '
                        : 'وللمطر خذ معك معطف مقاوم للمي للطريق. ')
                  : '')
        : !warmEvent
        ? ''
        : english
        ? 'For a wedding in the heat, look for breathable linen or a light, unlined formal outfit. '
        : 'لعرس بهالحرّ، بنصحك بطقم رسمي خفيف من الكتّان أو بليزر بدون بطانة ثقيلة. ';
    if (found.isEmpty) {
      final max = intent.maxPrice;
      final price = max == null
          ? ''
          : max.toStringAsFixed(max == max.roundToDouble() ? 0 : 2);
      final budget = max == null
          ? ''
          : english
          ? ' within $price shekels'
          : ' بحدود $price شيكل';
      final missing = english
          ? 'I couldn’t verify an available match$budget. Which item should I look for on its own?'
          : 'ما لقيت خيار متوفّر بقدر أتأكد إنه بناسب طلبك$budget. شو القطعة اللي بتحب أدوّر عليها لحالها؟';
      return advice + missing;
    }
    final first = found.first;
    final color = matchedColor(first);
    final stock = color != null
        ? (english
              ? ' The first item comes in ${_colorNames[color] ?? color}.'
              : ' الأول متوفّر باللون $color.')
        : intent.outfitColors.isNotEmpty && intent.colorsOptional
        ? (english
              ? ' The first item is a different color.'
              : ' أول خيار بلون مختلف عن اللي فضّلته.')
        : '';
    final rainNote =
        intent.rainLayer &&
            !ProductTraits.read(first.details).contains('rain') &&
            _hit(_text(first), _weather[OutfitWeather.rainy]!) == null
        ? (english
              ? ' The listing does not confirm rain protection.'
              : ' الوصف ما بأكّد إذا القطعة بتقاوم المطر.')
        : '';
    return advice + facts + stock + evidence(first, english) + rainNote;
  }

  static const _colorNames = {
    'كحلي': 'navy',
    'أسود': 'black',
    'أبيض': 'white',
    'أحمر': 'red',
    'أخضر': 'green',
    'أزرق': 'blue',
    'بني': 'brown',
    'بيج': 'beige',
    'رمادي': 'gray',
    'وردي': 'pink',
  };

  String evidence(CustomerProduct p, bool english) {
    final verified = ProductTraits.read(p.details);
    final matched = {
      ..._occasions,
      ..._seasons,
      ...intent.traits,
      if (intent.rainLayer) 'rain',
    }.intersection(verified);
    if (matched.isNotEmpty) {
      final summary = ProductTraits.summary(matched, english);
      return english
          ? ' The shop marked the first item for $summary.'
          : ' المحل حدّد للقطعة الأولى هالمواصفات: $summary.';
    }
    final text = _text(p);
    final hits = [
      _hit(text, _style),
      _hit(text, _climate),
    ].whereType<String>().join('، ');
    if (hits.isEmpty) return '';
    return english
        ? ' Matched these listing terms: $hits.'
        : ' رشّحتلك الأول لأنّه ببياناته مذكور «$hits».';
  }
}
