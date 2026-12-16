import 'dart:async';
import 'package:flutter/foundation.dart' show kIsWeb;

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../features/customer/domain/models/customer_product.dart';
import '../network/network_guard.dart';
import 'assistant_shop_action.dart';

/// Defaults to free-tier Cloud inference (Groq via Supabase `assistant-chat`)
/// across Android, iOS, and Web so devices skip the heavy 1.28 GB local model
/// download and reply in ~1 second. Pass `--dart-define=ASSISTANT_MODE=local`
/// to force on-device inference instead.
bool get assistantCloudEnabled =>
    kIsWeb || const String.fromEnvironment('ASSISTANT_MODE') != 'local';

class AssistantCloudException implements Exception {
  const AssistantCloudException(this.code);
  final String code;
}

class CloudConversationReply {
  const CloudConversationReply({
    required this.text,
    this.products,
    this.selected,
    this.selectedChanged = false,
    this.privateFacts = false,
    this.shopAction,
  });
  final String text;
  final List<CustomerProduct>? products;
  final CustomerProduct? selected;
  final bool selectedChanged, privateFacts;
  final AssistantShopAction? shopAction;
}

abstract interface class AssistantCloudConversation {
  Future<CloudConversationReply> send({
    required String message,
    required List<Map<String, String>> history,
    required List<String> productIds,
    required String? selectedId,
    required bool english,
  });
}

class AssistantCloudClient implements AssistantCloudConversation {
  AssistantCloudClient(this.client, {required this.userId});
  final SupabaseClient client;
  final String userId;

  @override
  Future<CloudConversationReply> send({
    required String message,
    required List<Map<String, String>> history,
    required List<String> productIds,
    required String? selectedId,
    required bool english,
  }) async {
    if (client.auth.currentUser?.id != userId) {
      throw const AssistantCloudException('unauthorized');
    }
    try {
      final response = await client.functions
          .invoke(
            'assistant-chat',
            body: {
              'message': message,
              'history': history,
              'productIds': productIds,
              'selectedId': selectedId,
              'english': english,
            },
          )
          .timeout(const Duration(seconds: 22));
      if (client.auth.currentUser?.id != userId) {
        throw const AssistantCloudException('unauthorized');
      }
      final data = response.data;
      if (data is! Map ||
          data['reply'] is! String ||
          (data['reply'] as String).trim().isEmpty) {
        throw const AssistantCloudException('invalid_response');
      }
      return CloudConversationReply(
        text: data['reply'] as String,
        products: data['products'] is List
            ? (data['products'] as List).map(_product).toList()
            : null,
        selected: data['selected'] is Map ? _product(data['selected']) : null,
        selectedChanged: data['selectedChanged'] == true,
        privateFacts: data['privateFacts'] == true,
        shopAction: AssistantShopAction.fromMap(data['shopAction']),
      );
    } on FunctionException catch (e) {
      final details = e.details;
      if (details is AppNetworkException &&
          details.kind == AppNetworkFailureKind.timeout) {
        throw const AssistantCloudException('timeout');
      }
      throw AssistantCloudException(
        details is Map && details['error'] is String
            ? details['error'] as String
            : e.status == 404
            ? 'assistant_not_configured'
            : 'temporarily_unavailable',
      );
    } on AppNetworkException catch (e) {
      throw AssistantCloudException(
        e.kind == AppNetworkFailureKind.timeout
            ? 'timeout'
            : 'temporarily_unavailable',
      );
    } on TimeoutException {
      throw const AssistantCloudException('timeout');
    }
  }

  static CustomerProduct _product(dynamic value) {
    final row = Map<String, dynamic>.from(value as Map);
    return CustomerProduct.fromMap(
      row,
      variants: (row['variants'] as List? ?? [])
          .map(
            (v) => ProductVariant.fromMap(Map<String, dynamic>.from(v as Map)),
          )
          .toList(),
      images: (row['images'] as List? ?? [])
          .map((v) => ProductImage.fromMap(Map<String, dynamic>.from(v as Map)))
          .toList(),
    );
  }
}
