/// Stable keys shared by the merchant editor and the local shopping assistant.
/// Labels are display-only. Unchecked suggestions never enter the product.
class ProductTraits {
  static const field = 'shopping_tags';
  static const groups = {
    'season': (
      'الفصول المناسبة',
      'Seasons',
      {
        'spring': ('الربيع', 'Spring'),
        'summer': ('الصيف', 'Summer'),
        'autumn': ('الخريف', 'Autumn'),
        'winter': ('الشتاء', 'Winter'),
      },
    ),
    'occasion': (
      'المناسبات',
      'Occasions',
      {
        'campus': ('الجامعة', 'Campus'),
        'work': ('العمل والمقابلات', 'Work & interviews'),
        'wedding': ('الأعراس والحفلات', 'Weddings & parties'),
        'everyday': ('الخروجات اليومية', 'Everyday'),
        'exercise': ('الرياضة', 'Exercise'),
        'travel': ('السفر', 'Travel'),
        'home': ('المنزل', 'Home'),
        'beach': ('الشاطئ', 'Beach'),
      },
    ),
    'style': (
      'نمط اللباس',
      'Style',
      {
        'casual': ('كاجوال', 'Casual'),
        'formal': ('رسمي', 'Formal'),
        'smart': ('شبه رسمي', 'Smart casual'),
        'sporty': ('رياضي', 'Sporty'),
        'classic': ('كلاسيكي', 'Classic'),
        'modern': ('عصري', 'Modern'),
        'street': ('ستريت وير', 'Streetwear'),
        'modest': ('محتشم', 'Modest'),
      },
    ),
    'features': (
      'خصائص مؤكدة',
      'Verified features',
      {
        'rain': ('مقاوم للماء', 'Water resistant'),
        'breathable': ('قابل للتهوية', 'Breathable'),
        'warm': ('يدفّي', 'Warm'),
        'cool': ('مناسب للحر', 'For hot weather'),
        'lined': ('مبطّن', 'Lined'),
        'stretch': ('مرن', 'Stretch'),
      },
    ),
    'weight': (
      'وزن القماش',
      'Fabric weight',
      {
        'light': ('خفيف', 'Lightweight'),
        'medium': ('متوسط', 'Midweight'),
        'heavy': ('ثقيل', 'Heavyweight'),
      },
    ),
    'fit': (
      'القصّة',
      'Fit',
      {
        'slim': ('ضيقة', 'Slim'),
        'regular': ('عادية', 'Regular'),
        'relaxed': ('واسعة', 'Relaxed'),
        'oversized': ('أوفرسايز', 'Oversized'),
      },
    ),
    'audience': (
      'الفئة المناسبة',
      'Suitable for',
      {
        'women': ('نساء', 'Women'),
        'men': ('رجال', 'Men'),
        'kids': ('أطفال', 'Kids'),
      },
    ),
  };
  static const single = {'fit', 'weight'};
  static final labels = {for (final group in groups.values) ...group.$3};
  static Set<String> keys(String group) => groups[group]!.$3.keys.toSet();
  static String label(String key, bool en) =>
      en ? labels[key]!.$2 : labels[key]!.$1;
  static String summary(Iterable<String> values, bool en) =>
      values.map((key) => label(key, en)).join(en ? ', ' : '، ');

  static Set<String> read(Map<String, dynamic> details) {
    final raw = details[field];
    if (raw is! Map) return {};
    return {
      for (final key in labels.keys)
        if (raw[key] == true) key,
    };
  }

  static Map<String, dynamic> write(
    Map<String, dynamic> details,
    Set<String> selected,
  ) {
    final next = {...details};
    final old = next.remove(field);
    final tags = <String, dynamic>{
      if (old is Map)
        for (final e in old.entries)
          if (e.key is String && !labels.containsKey(e.key))
            e.key as String: e.value,
      for (final key in selected)
        if (labels.containsKey(key)) key: true,
    };
    if (tags.isNotEmpty) next[field] = tags;
    return next;
  }

  static Set<String> toggle(Set<String> selected, String group, String key) {
    final next = {...selected};
    if (!next.remove(key)) {
      if (single.contains(group)) next.removeAll(keys(group));
      next.add(key);
    }
    return next;
  }

  // Small on-device vocabulary, used only to propose editable selections.
  static const cues = {
    'spring': r'ربيع|\bspring\b',
    'summer': r'صيف|\bsummer\b',
    'autumn': r'خريف|\b(?:autumn|fall)\b',
    'winter': r'شتو|شتاء|صوف|مبطن|\b(?:winter|wool|fleece)\b',
    'work': r'للعمل|مقابلات|مكتب|\b(?:office|workwear|business)\b',
    'campus': r'جامع[هي]|\bcampus\b',
    'wedding': r'عرس|اعراس|زفاف|سهره|حفلات|\b(?:wedding|evening|gala)\b',
    'exercise': r'رياض|تمرين|\b(?:training|gym|running)\b',
    'everyday': r'يومي|\beveryday\b',
    'beach': r'شاطئ|سباح|\b(?:swimwear|beach)\b',
    'travel': r'للسفر|\btravel\b',
    'home': r'منزل|بيجام|\b(?:loungewear|pajamas)\b',
    'smart': r'شبه رسمي|سمارت كاجوال|smart casual',
    'formal': r'رسمي|\bformal\b',
    'casual': r'كاجوال|\bcasual\b',
    'sporty': r'رياضي|\bsporty\b',
    'classic': r'كلاسيك|\bclassic\b',
    'modern': r'عصري|\bmodern\b',
    'street': r'ستريت وير|streetwear',
    'modest': r'محتشم|modest',
    'warm': r'داف[ئي]|يدفي|صوف|\b(?:thermal|warm|wool)\b',
    'cool': r'مناسب للحر|للحراره|hot weather',
    'lined': r'مبطن|\blined\b',
    'rain': r'مقاوم للماء|مقاوم للمي|ضد الماء|waterproof|water.resistant',
    'breathable': r'تهويه|يتنفس|breathable',
    'stretch': r'مطاطي|مرن|\bstretch\b',
    'light': r'خفيف|lightweight',
    'heavy': r'ثقيل|heavyweight',
    'oversized': r'اوفر ?سايز|oversize',
    'slim': r'سليم فت|slim fit',
    'regular': r'قصه عاديه|regular fit',
    'relaxed': r'قصه واسعه|relaxed fit',
    'women': r'نسائ|حريم|\bwomen',
    'men': r'رجال|\bmen',
    'kids': r'اطفال|\bkids\b',
  };
  static final _patterns = cues.map((k, v) => MapEntry(k, RegExp(v)));
  static Set<String> suggest(String text) {
    final norm = text
        .toLowerCase()
        .replaceAll(RegExp('[أإآ]'), 'ا')
        .replaceAll('ة', 'ه')
        .replaceAll(RegExp(r'[\u064B-\u065Fـ]'), '');
    final result = <String>{};
    for (final entry in _patterns.entries) {
      for (final match in entry.value.allMatches(norm)) {
        if (RegExp(
          r'(?:غير|مش|بدون|ليس|not|non|without)[ -]+$',
        ).hasMatch(norm.substring(0, match.start)))
          continue;
        result.add(entry.key);
        break;
      }
    }
    if (result.contains('smart')) result.removeAll(['formal', 'casual']);
    for (final group in single) {
      if (result.intersection(keys(group)).length > 1)
        result.removeAll(keys(group));
    }
    return result;
  }
}
