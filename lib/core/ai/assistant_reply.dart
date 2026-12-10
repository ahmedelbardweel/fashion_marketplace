import '../../features/customer/domain/models/customer_product.dart';

/// Prices and availability are rendered from returned rows, not model prose.
/// Arabic responses use warm, natural Palestinian dialect.
class AssistantReply {
  static String search(
    List<CustomerProduct> products, {
    required bool english,
    bool lowStock = false,
  }) {
    if (products.isEmpty) {
      return english
          ? 'No matching products were found. Try a different size, color or price.'
          : 'والله ما لقيت إشي مطابق هسّا. جرّب تغيّر اللون أو المقاس أو السعر.';
    }
    final first = products.first;
    final firstName = _name(first, english);
    final firstPrice = price(first, english);

    if (english) {
      final low = lowStock
          ? ' These have an active variant with 3 units or fewer.'
          : '';
      return 'Here are ${products.length} matching products.$low First: $firstName, $firstPrice. Which product would you like to see?';
    }

    final low = lowStock
        ? ' كل واحد فيهم فيه مقاس أو لون مخزونه قليل (٣ قطع أو أقل).'
        : '';

    if (products.length == 1) {
      return 'لقيتلك خيار واحد مرتّب!$low $firstName بـ $firstPrice. بدك تشوف تفاصيله؟';
    }
    return 'لقيتلك ${products.length} خيارات مرتّبة!$low أول واحد: $firstName بـ $firstPrice. أي واحد حابب تشوف تفاصيله؟';
  }

  static String price(CustomerProduct p, bool en) {
    final val = p.effectivePrice;
    final formatted = val == val.roundToDouble()
        ? val.toInt().toString()
        : val.toStringAsFixed(2);
    return '$formatted ${en ? 'shekels' : 'شيكل'}';
  }

  static String details(
    CustomerProduct p, {
    required bool english,
    String field = 'all',
  }) {
    String label(String ar, String en) => english ? en : ar;
    final available = p.variants
        .where((v) => v.isActive && v.stock > 0)
        .toList();
    final sizes = available
        .map((v) => v.size)
        .where((v) => v.isNotEmpty)
        .toSet()
        .join('، ');
    final colors = available
        .map((v) => v.color)
        .where((v) => v.isNotEmpty)
        .toSet()
        .join('، ');
    final stock = p.variants
        .where((v) => v.isActive)
        .fold<int>(0, (sum, v) => sum + v.stock);
    final material = (p.details[english ? 'material_en' : 'material'] ??
            p.details['material'])
        ?.toString()
        .trim();
    final description =
        (english ? p.descriptionEn ?? p.description : p.description)?.trim();
    final missing = label('مش مذكورة', 'Not specified');
    final values = <String, String>{
      'price': english
          ? 'Price: ${price(p, true)}.'
          : 'سعره ${price(p, false)}.',
      'material': english
          ? 'Material: ${material == null || material.isEmpty ? missing : material}.'
          : 'خامته: ${material == null || material.isEmpty ? missing : material}.',
      'sizes': english
          ? 'Available sizes: ${sizes.isEmpty ? 'None' : sizes}.'
          : 'المقاسات المتوفرة: ${sizes.isEmpty ? 'فش مقاسات هسّا' : sizes}.',
      'colors': english
          ? 'Available colors: ${colors.isEmpty ? 'None' : colors}.'
          : 'الألوان المتوفرة: ${colors.isEmpty ? 'فش ألوان هسّا' : colors}.',
      'stock': english
          ? 'Total available stock: $stock.'
          : 'الكمية المتوفرة بالمخزون: $stock قطعة.',
      'description': english
          ? 'Description: ${description == null || description.isEmpty ? missing : description}.'
          : 'الوصف: ${description == null || description.isEmpty ? missing : description}.',
    };
    final body = field == 'all'
        ? [
            values['price'],
            values['material'],
            values['sizes'],
            values['colors'],
          ].join(' ')
        : values[field] ?? missing;
    return '${_name(p, english)}. $body';
  }

  static String _name(CustomerProduct p, bool english) =>
      english ? p.nameEn ?? p.name : p.name;
}
