import '../../../../core/l10n/auto_translate_service.dart';

class CustomerShop {
  const CustomerShop({
    required this.id,
    required this.name,
    this.nameEn,
    this.deliveryFee = 0,
    this.description,
    this.descriptionEn,
    this.city,
    this.address,
    this.logoPath,
    this.coverPath,
    this.productsCount = 0,
  });

  factory CustomerShop.fromMap(Map<String, dynamic> map, {int productsCount = 0}) {
    return CustomerShop(
      id: map['id']?.toString() ?? '',
      name: map['name']?.toString() ?? 'متجر',
      nameEn: map['name_en']?.toString(),
      deliveryFee: (map['delivery_fee'] as num?)?.toDouble() ?? 0.0,
      description: map['description']?.toString(),
      descriptionEn: map['description_en']?.toString(),
      city: map['city']?.toString(),
      address: map['address']?.toString(),
      logoPath: map['logo_path']?.toString(),
      coverPath: map['cover_path']?.toString(),
      productsCount: productsCount,
    );
  }

  final String id;
  final String name;
  final String? nameEn;
  final double deliveryFee;
  final String? description;
  final String? descriptionEn;
  final String? city;
  final String? address;
  final String? logoPath;
  final String? coverPath;
  final int productsCount;

  String get localizedName =>
      AutoTranslateService.localizedText(ar: name, en: nameEn);

  String? get localizedDescription => description == null
      ? null
      : AutoTranslateService.localizedText(
          ar: description!,
          en: descriptionEn,
        );
}
