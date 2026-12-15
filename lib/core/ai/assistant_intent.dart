import 'product_traits.dart';

enum AssistantAction { search, details, help }

enum OutfitStyle { any, celebration, business, casual, sport, beach }

enum OutfitWeather { any, hot, cold, rainy }

/// The model can select a read operation and filters, never SQL, a role or an ID.
class AssistantIntent {
  const AssistantIntent({
    this.action = AssistantAction.search,
    this.query = '',
    this.color = '',
    this.outfitColors = const [],
    this.colorsOptional = false,
    this.size = '',
    this.minPrice,
    this.maxPrice,
    this.cheapestFirst = false,
    this.inStock = false,
    this.lowStock = false,
    this.resultIndex = 0,
    this.field = 'all',
    this.style = OutfitStyle.any,
    this.weather = OutfitWeather.any,
    this.rainLayer = false,
    this.smartCasual = false,
    this.exclude = '',
    this.traits = const [],
  });

  final AssistantAction action;
  final OutfitStyle style;
  final OutfitWeather weather;
  final bool rainLayer, smartCasual;
  final String exclude;
  final List<String> traits;
  final List<String> outfitColors;
  final bool colorsOptional;
  bool get needsRanking =>
      traits.isNotEmpty ||
      outfitColors.isNotEmpty ||
      style != OutfitStyle.any ||
      weather != OutfitWeather.any ||
      exclude.isNotEmpty;
  final String query, color, size, field;
  final double? minPrice, maxPrice;
  final bool cheapestFirst, inStock, lowStock;

  /// One-based result index; zero means the selected product.
  final int resultIndex;

  factory AssistantIntent.fromJson(Map<String, dynamic> json) {
    String text(String key, int max) {
      final value = json[key];
      if (value is! String || value.length > max) {
        throw const FormatException('Invalid filter');
      }
      return value.trim();
    }

    double? price(String key) {
      final value = json[key];
      if (value == null) return null;
      if (value is! num || !value.isFinite || value < 0 || value > 1000000) {
        throw const FormatException('Invalid price');
      }
      return value.toDouble();
    }

    final action = AssistantAction.values.byName(text('action', 12));
    final min = price('minPrice'), max = price('maxPrice');
    if (min != null && max != null && min > max) {
      throw const FormatException('Invalid price range');
    }
    final index = json['resultIndex'];
    if (index is! int || index < 0 || index > 6) {
      throw const FormatException('Invalid result index');
    }
    final field = text('field', 20);
    if (!const [
      'all',
      'price',
      'material',
      'sizes',
      'colors',
      'stock',
      'description',
    ].contains(field)) {
      throw const FormatException('Invalid detail field');
    }
    for (final key in ['cheapestFirst', 'inStock', 'lowStock']) {
      if (json[key] is! bool) throw const FormatException('Invalid flag');
    }
    return AssistantIntent(
      traits:
          (json['traits'] as List?)
              ?.whereType<String>()
              .where(ProductTraits.labels.containsKey)
              .toSet()
              .toList() ??
          const [],
      outfitColors:
          (json['outfitColors'] as List?)
              ?.whereType<String>()
              .take(6)
              .toList() ??
          const [],
      colorsOptional: json['colorsOptional'] == true,
      style: OutfitStyle.values.byName(json['style'] as String? ?? 'any'),
      weather: OutfitWeather.values.byName(json['weather'] as String? ?? 'any'),
      rainLayer: json['rainLayer'] == true,
      smartCasual: json['smartCasual'] == true,
      exclude: json.containsKey('exclude') ? text('exclude', 48) : '',
      action: action,
      query: text('query', 100),
      color: text('color', 40),
      size: text('size', 20),
      minPrice: min,
      maxPrice: max,
      cheapestFirst: json['cheapestFirst'] as bool,
      inStock: json['inStock'] as bool,
      lowStock: json['lowStock'] as bool,
      resultIndex: index,
      field: field,
    );
  }

  Map<String, dynamic> toJson() => {
    if (traits.isNotEmpty) 'traits': traits,
    if (outfitColors.isNotEmpty) 'outfitColors': outfitColors,
    if (colorsOptional) 'colorsOptional': true,
    'style': style.name,
    'weather': weather.name,
    if (rainLayer) 'rainLayer': true,
    if (smartCasual) 'smartCasual': true,
    'exclude': exclude,
    'action': action.name,
    'query': query,
    'color': color,
    'size': size,
    'minPrice': minPrice,
    'maxPrice': maxPrice,
    'cheapestFirst': cheapestFirst,
    'inStock': inStock,
    'lowStock': lowStock,
    'resultIndex': resultIndex,
    'field': field,
  };

  static const schema = <String, dynamic>{
    'type': 'object',
    'properties': {
      'style': {
        'type': 'string',
        'enum': ['any', 'celebration', 'business', 'casual', 'sport', 'beach'],
      },
      'weather': {
        'type': 'string',
        'enum': ['any', 'hot', 'cold', 'rainy'],
      },
      'exclude': {'type': 'string'},
      'action': {
        'type': 'string',
        'enum': ['search', 'details', 'help'],
      },
      'query': {'type': 'string'},
      'color': {'type': 'string'},
      'size': {'type': 'string'},
      'minPrice': {
        'type': ['number', 'null'],
      },
      'maxPrice': {
        'type': ['number', 'null'],
      },
      'cheapestFirst': {'type': 'boolean'},
      'inStock': {'type': 'boolean'},
      'lowStock': {'type': 'boolean'},
      'resultIndex': {'type': 'integer', 'minimum': 0, 'maximum': 6},
      'field': {
        'type': 'string',
        'enum': [
          'all',
          'price',
          'material',
          'sizes',
          'colors',
          'stock',
          'description',
        ],
      },
    },
    'required': [
      'action',
      'query',
      'color',
      'size',
      'minPrice',
      'maxPrice',
      'cheapestFirst',
      'inStock',
      'lowStock',
      'resultIndex',
      'field',
      'style',
      'weather',
      'exclude',
    ],
    'additionalProperties': false,
  };
}
