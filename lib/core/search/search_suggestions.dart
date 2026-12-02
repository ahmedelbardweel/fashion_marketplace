class SearchCategorySuggestion {
  const SearchCategorySuggestion({required this.id, required this.name});

  final String id;
  final String name;

  factory SearchCategorySuggestion.fromMap(Map<String, dynamic> map) {
    return SearchCategorySuggestion(
      id: map['id']?.toString() ?? '',
      name: map['name']?.toString() ?? '',
    );
  }
}

class SearchShopSuggestion {
  const SearchShopSuggestion({
    required this.id,
    required this.name,
    this.logoPath,
  });

  final String id;
  final String name;
  final String? logoPath;

  factory SearchShopSuggestion.fromMap(Map<String, dynamic> map) {
    return SearchShopSuggestion(
      id: map['id']?.toString() ?? '',
      name: map['name']?.toString() ?? '',
      logoPath: map['logo_path']?.toString(),
    );
  }
}

class SearchProductSuggestion {
  const SearchProductSuggestion({
    required this.id,
    required this.name,
    required this.price,
    this.discountPercent = 0,
    this.categoryName,
    this.coverImage,
  });

  final String id;
  final String name;
  final double price;
  final int discountPercent;
  final String? categoryName;
  final String? coverImage;

  factory SearchProductSuggestion.fromMap(Map<String, dynamic> map) {
    return SearchProductSuggestion(
      id: map['id']?.toString() ?? '',
      name: map['name']?.toString() ?? '',
      price: (map['price'] as num?)?.toDouble() ?? 0,
      discountPercent: (map['discount_percent'] as num?)?.toInt() ?? 0,
      categoryName: map['category_name']?.toString(),
      coverImage: map['cover_image']?.toString(),
    );
  }
}

class SearchSuggestionsResult {
  const SearchSuggestionsResult({
    this.categories = const [],
    this.shops = const [],
    this.products = const [],
  });

  static const SearchSuggestionsResult empty = SearchSuggestionsResult();

  final List<SearchCategorySuggestion> categories;
  final List<SearchShopSuggestion> shops;
  final List<SearchProductSuggestion> products;

  bool get isEmpty => categories.isEmpty && shops.isEmpty && products.isEmpty;

  factory SearchSuggestionsResult.fromMap(Map<String, dynamic> map) {
    List<T> parseList<T>(
      dynamic raw,
      T Function(Map<String, dynamic>) builder,
    ) {
      if (raw is! List) return const [];
      return raw
          .whereType<Map>()
          .map((item) => builder(Map<String, dynamic>.from(item)))
          .toList();
    }

    return SearchSuggestionsResult(
      categories: parseList(
        map['categories'],
        SearchCategorySuggestion.fromMap,
      ),
      shops: parseList(map['shops'], SearchShopSuggestion.fromMap),
      products: parseList(map['products'], SearchProductSuggestion.fromMap),
    );
  }
}
