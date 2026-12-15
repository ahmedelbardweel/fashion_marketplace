import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app_design.dart';

/// All bundled monochrome seasonal app launcher icons available on Android
/// (`<activity-alias>`) and iOS (`Alternate App Icon Sets`).
enum SeasonalAppIcon {
  defaultIcon(
    key: 'default',
    labelAr: 'الأساسي',
    labelEn: 'Default',
    subtitleAr: 'الشعار الرسمي بالأبيض والأسود',
    subtitleEn: 'Signature monochrome emblem',
    isDark: false,
  ),
  dark(
    key: 'dark',
    labelAr: 'الأسود الكروم',
    labelEn: 'Noir Chrome',
    subtitleAr: 'شعار فضي لامع على أسود فاخر',
    subtitleEn: 'Glossy chrome emblem on matte black',
    isDark: true,
  ),
  darkSatin(
    key: 'dark_satin',
    labelAr: 'الأسود الحالك',
    labelEn: 'Noir Satin',
    subtitleAr: 'شعار ساتان مضيء على أسود عميق',
    subtitleEn: 'Satin silver emblem on pitch black',
    isDark: true,
  ),
  darkBrushed(
    key: 'dark_brushed',
    labelAr: 'الأسود المطفي',
    labelEn: 'Noir Brushed',
    subtitleAr: 'شعار بلاتيني مصقول بظل فاخر',
    subtitleEn: 'Brushed platinum emblem on obsidian',
    isDark: true,
  ),
  ramadan(
    key: 'ramadan',
    labelAr: 'رمضان الذهبي',
    labelEn: 'Ramadan Gold',
    subtitleAr: 'هلال ذهبي وفوانيس وانعكاس ليلي',
    subtitleEn: 'Golden crescent & lanterns reflection',
    isDark: true,
  ),
  ramadanMosque(
    key: 'ramadan_mosque',
    labelAr: 'ليالي رمضان',
    labelEn: 'Ramadan Nights',
    subtitleAr: 'هلال مضيء مع مسجد وفوانيس',
    subtitleEn: 'Crescent moon & glowing mosque skyline',
    isDark: true,
  ),
  ramadanRoyal(
    key: 'ramadan_royal',
    labelAr: 'رمضان الملكي',
    labelEn: 'Ramadan Royal',
    subtitleAr: 'إصدار رمضان الفاخر باللون الشمباني',
    subtitleEn: 'Champagne gold Ramadan royal edition',
    isDark: true,
  ),
  eid(
    key: 'eid',
    labelAr: 'عيد مبارك',
    labelEn: 'Eid Mubarak',
    subtitleAr: 'هلال ذهبي وفوانيس وعبارة عيد مبارك',
    subtitleEn: 'Warm gold Eid Mubarak celebration',
    isDark: false,
  ),
  eidCrescent(
    key: 'eid_crescent',
    labelAr: 'هلال العيد',
    labelEn: 'Eid Crescent',
    subtitleAr: 'قوس إسلامي ذهبي وفوانيس معلّقة',
    subtitleEn: 'Golden Islamic arch & twin lanterns',
    isDark: false,
  ),
  eidGifts(
    key: 'eid_gifts',
    labelAr: 'هدايا العيد',
    labelEn: 'Eid Gifts',
    subtitleAr: 'هلال العيد مع صناديق الهدايا',
    subtitleEn: 'Festive Eid arch with gift boxes',
    isDark: false,
  ),
  blackFriday(
    key: 'black_friday',
    labelAr: 'بلاك فرايدي',
    labelEn: 'Black Friday',
    subtitleAr: 'تخفيضات حتى 70% بإضاءة نيون حمراء',
    subtitleEn: 'Neon red Black Friday up to 70% off',
    isDark: true,
  ),
  whiteFriday(
    key: 'white_friday',
    labelAr: 'الجمعة البيضاء',
    labelEn: 'White Friday',
    subtitleAr: 'بطاقة White Friday الحمراء على رخام أبيض',
    subtitleEn: 'White marble with crimson Friday tag',
    isDark: false,
  ),
  vipSale(
    key: 'vip_sale',
    labelAr: 'عروض VIP',
    labelEn: 'VIP Sale',
    subtitleAr: 'شعار ذهبي وحلقة نيون حمراء للخصومات',
    subtitleEn: 'Gold emblem & crimson halo VIP sale',
    isDark: true,
  ),
  flashSale(
    key: 'flash_sale',
    labelAr: 'عروض فلاش',
    labelEn: 'Flash Sale',
    subtitleAr: 'شعار متوهج مع بطاقة خصم وحقيبة تسوق',
    subtitleEn: 'Dark crimson flash sale & shopping bag',
    isDark: true,
  ),
  whiteSale(
    key: 'white_sale',
    labelAr: 'تخفيضات أبيض',
    labelEn: 'White Sale',
    subtitleAr: 'بطاقة خصم حمراء % SALE على خلفية بيضاء',
    subtitleEn: 'Crisp white marble with % SALE tag',
    isDark: false,
  ),
  whiteSaleRibbon(
    key: 'white_sale_ribbon',
    labelAr: 'موسم التخفيضات',
    labelEn: 'Sale Ribbon',
    subtitleAr: 'شريط SALE أحمر مع أيقونة سلة تسوق',
    subtitleEn: 'White marble with red SALE ribbon',
    isDark: false,
  ),
  winter(
    key: 'winter',
    labelAr: 'الشتاء',
    labelEn: 'Winter',
    subtitleAr: 'تشكيلة الشتاء والثلوج',
    subtitleEn: 'Winter snowflake collection',
    isDark: true,
  ),
  summer(
    key: 'summer',
    labelAr: 'الصيف',
    labelEn: 'Summer',
    subtitleAr: 'أشعة الصيف والتشكيلة الصيفية',
    subtitleEn: 'Radiant summer sun rays',
    isDark: false,
  ),
  spring(
    key: 'spring',
    labelAr: 'الربيع',
    labelEn: 'Spring',
    subtitleAr: 'أزهار الربيع والأناقة الهادئة',
    subtitleEn: 'Minimalist spring blossoms',
    isDark: false,
  ),
  newYear(
    key: 'new_year',
    labelAr: 'رأس السنة',
    labelEn: 'New Year',
    subtitleAr: 'احتفالات العام الجديد',
    subtitleEn: 'New Year fireworks edition',
    isDark: true,
  ),
  backToSchool(
    key: 'back_to_school',
    labelAr: 'العودة للمدارس',
    labelEn: 'Back to School',
    subtitleAr: 'موسم المدارس والجامعات',
    subtitleEn: 'Campus & school season',
    isDark: false,
  );

  const SeasonalAppIcon({
    required this.key,
    required this.labelAr,
    required this.labelEn,
    required this.subtitleAr,
    required this.subtitleEn,
    required this.isDark,
  });

  final String key;
  final String labelAr;
  final String labelEn;
  final String subtitleAr;
  final String subtitleEn;
  final bool isDark;

  String get localizedLabel => AppLang.isEn ? labelEn : labelAr;
  String get localizedSubtitle => AppLang.isEn ? subtitleEn : subtitleAr;
  String get assetPath => 'assets/images/app_icons/$key.png';

  static SeasonalAppIcon fromKey(String? raw) {
    final normalized = (raw ?? '').trim().toLowerCase();
    for (final value in SeasonalAppIcon.values) {
      if (value.key == normalized) return value;
    }
    return SeasonalAppIcon.defaultIcon;
  }
}

/// Server-driven seasonal icon configuration (with optional automatic schedule).
class SeasonalAppIconConfig {
  const SeasonalAppIconConfig({
    required this.icon,
    required this.effectiveIcon,
    this.startsAt,
    this.endsAt,
    this.updatedAt,
  });

  static const SeasonalAppIconConfig fallback = SeasonalAppIconConfig(
    icon: SeasonalAppIcon.defaultIcon,
    effectiveIcon: SeasonalAppIcon.defaultIcon,
  );

  final SeasonalAppIcon icon;
  final SeasonalAppIcon effectiveIcon;
  final DateTime? startsAt;
  final DateTime? endsAt;
  final DateTime? updatedAt;

  bool get hasSchedule => startsAt != null || endsAt != null;

  factory SeasonalAppIconConfig.fromMap(Map<String, dynamic> map) {
    final configured = SeasonalAppIcon.fromKey(map['icon_key']?.toString());
    final effective = SeasonalAppIcon.fromKey(
      map['effective_icon_key']?.toString() ?? map['icon_key']?.toString(),
    );
    DateTime? parseDt(dynamic raw) {
      if (raw == null) return null;
      final str = raw.toString().trim();
      if (str.isEmpty) return null;
      return DateTime.tryParse(str)?.toLocal();
    }

    return SeasonalAppIconConfig(
      icon: configured,
      effectiveIcon: effective,
      startsAt: parseDt(map['starts_at']),
      endsAt: parseDt(map['ends_at']),
      updatedAt: parseDt(map['updated_at']),
    );
  }
}

/// Synchronizes the native phone home-screen launcher icon (Android
/// `<activity-alias>` and iOS `setAlternateIconName`) automatically from
/// Supabase (`public.get_active_app_icon()`), with offline caching.
///
/// - **iOS**: switches automatically via `setAlternateIconName`.
/// - **Android**: queues the switch and applies it silently when the app
///   transitions to background (`paused`) so the launcher never interrupts
///   active browsing.
class AppLauncherIconService {
  AppLauncherIconService._();

  static final AppLauncherIconService instance = AppLauncherIconService._();
  static const MethodChannel _channel = MethodChannel('fashion/app_icon');
  static const String _cachedKeyPref = 'active_seasonal_app_icon_key';
  static const Duration _syncThrottle = Duration(minutes: 2);

  final ValueNotifier<SeasonalAppIconConfig> activeConfig =
      ValueNotifier<SeasonalAppIconConfig>(SeasonalAppIconConfig.fallback);

  SeasonalAppIcon? _pendingIcon;
  SeasonalAppIcon? _lastAppliedIcon;
  DateTime? _lastSyncAt;
  bool _syncing = false;

  bool get _isAndroid => !kIsWeb && Platform.isAndroid;
  bool get _isIos => !kIsWeb && Platform.isIOS;

  /// Fetches the active seasonal icon from Supabase (throttled unless [force]
  /// is true) and automatically updates the native launcher icon if changed.
  Future<SeasonalAppIconConfig> syncFromServer({bool force = false}) async {
    if (_syncing) return activeConfig.value;
    final now = DateTime.now();
    if (!force &&
        _lastSyncAt != null &&
        now.difference(_lastSyncAt!) < _syncThrottle) {
      return activeConfig.value;
    }
    _syncing = true;
    try {
      await _hydrateCachedIconIfNeeded();
      final raw = await Supabase.instance.client.rpc('get_active_app_icon');
      if (raw is Map) {
        final cfg = SeasonalAppIconConfig.fromMap(
          Map<String, dynamic>.from(raw),
        );
        _lastSyncAt = DateTime.now();
        await applyConfig(cfg);
        return cfg;
      }
    } catch (_) {
      // Safe no-op when offline or before migration 060 is applied.
      await _hydrateCachedIconIfNeeded();
    } finally {
      _syncing = false;
    }
    return activeConfig.value;
  }

  Future<void> _hydrateCachedIconIfNeeded() async {
    if (_lastAppliedIcon != null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final cached = prefs.getString(_cachedKeyPref);
      if (cached != null && cached.isNotEmpty) {
        final icon = SeasonalAppIcon.fromKey(cached);
        _lastAppliedIcon = icon;
        if (activeConfig.value == SeasonalAppIconConfig.fallback) {
          activeConfig.value = SeasonalAppIconConfig(
            icon: icon,
            effectiveIcon: icon,
          );
        }
      }
    } catch (_) {
      // Ignore storage errors in tests or restricted environments.
    }
  }

  /// Applies a freshly fetched or admin-saved [SeasonalAppIconConfig].
  Future<void> applyConfig(SeasonalAppIconConfig config) async {
    activeConfig.value = config;
    scheduleSeasonalIcon(config.effectiveIcon);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_cachedKeyPref, config.effectiveIcon.key);
    } catch (_) {
      // Ignore storage failures.
    }
  }

  /// Schedules switching the home-screen launcher icon to [icon].
  /// Applies immediately on iOS; defers silently until background on Android.
  void scheduleSeasonalIcon(SeasonalAppIcon icon) {
    if (kIsWeb) return;
    if (_isIos) {
      unawaited(_applyNative(icon));
      return;
    }
    if (_isAndroid) {
      if (_lastAppliedIcon == icon) {
        _pendingIcon = null;
        return;
      }
      _pendingIcon = icon;
    }
  }

  /// Flushes any pending Android launcher icon switch when the app is paused.
  Future<void> flushPendingIfNeeded() async {
    final target = _pendingIcon;
    if (target == null || !_isAndroid) return;
    _pendingIcon = null;
    await _applyNative(target);
  }

  Future<void> _applyNative(SeasonalAppIcon icon) async {
    if (_lastAppliedIcon == icon) return;
    try {
      final applied = await _channel.invokeMethod<bool>('setIcon', {
        'icon': icon.key,
      });
      if (applied == true) {
        _lastAppliedIcon = icon;
      }
    } catch (_) {
      // Safe no-op on desktop/tests or unsupported launchers.
    }
  }
}
