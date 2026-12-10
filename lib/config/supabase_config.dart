import 'package:fashion_marketplace/core/l10n/app_translations.dart';
import 'package:fashion_marketplace/core/network/network_guard.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class SupabaseConfig {
  SupabaseConfig._();

  static String get url {
    final value = dotenv.env['SUPABASE_URL']?.trim() ?? '';
    if (value.isEmpty || value.contains('YOUR_PROJECT')) {
      throw StateError(
        'SUPABASE_URL غير مضبوط. حدّث ملف .env بقيم مشروعك.'.tr,
      );
    }
    return value;
  }

  static String get anonKey {
    final value = dotenv.env['SUPABASE_ANON_KEY']?.trim() ?? '';
    if (value.isEmpty || value.contains('YOUR_ANON_KEY')) {
      throw StateError(
        'SUPABASE_ANON_KEY غير مضبوط. حدّث ملف .env بقيم مشروعك.'.tr,
      );
    }
    return value;
  }

  static String get googleWebClientId =>
      dotenv.env['GOOGLE_WEB_CLIENT_ID']?.trim() ?? '';

  static String get googleIosClientId =>
      dotenv.env['GOOGLE_IOS_CLIENT_ID']?.trim() ?? '';

  /// Optional custom web base URL for shared product links (e.g. https://inshow.vercel.app).
  /// Falls back automatically to the project's Supabase Edge Function (`product-share`).
  static String get shareBaseUrl =>
      dotenv.env['APP_SHARE_BASE_URL']?.trim() ?? '';

  /// Optional store URLs (set once published on Google Play / App Store).
  static String get playStoreUrl =>
      dotenv.env['PLAY_STORE_URL']?.trim() ?? '';

  static String get appStoreUrl =>
      dotenv.env['APP_STORE_URL']?.trim() ?? '';

  static Future<void> initialize() async {
    await Supabase.initialize(
      url: url,
      publishableKey: anonKey,
      httpClient: AppHttpClient(),
      authOptions: const FlutterAuthClientOptions(
        authFlowType: AuthFlowType.pkce,
      ),
    );
  }

  static SupabaseClient get client => Supabase.instance.client;
}
