import 'dart:async';
import 'dart:convert';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:workmanager/workmanager.dart';

import '../../config/supabase_config.dart';
import '../../features/admin/domain/models/catalog_models.dart';
import '../offline/local_database.dart';
import '../offline/network_monitor_service.dart';
import '../offline/offline_sync_engine.dart';
import 'notification_models.dart';

enum PushPermissionStatus {
  unknown,
  granted,
  provisional,
  denied,
  permanentlyDenied,
}

class PushTestResult {
  const PushTestResult({
    required this.ok,
    required this.viaFcm,
    required this.message,
  });

  final bool ok;
  final bool viaFcm;
  final String message;
}

extension PushPermissionStatusX on PushPermissionStatus {
  bool get isGranted =>
      this == PushPermissionStatus.granted ||
      this == PushPermissionStatus.provisional;
}

const String _bgSyncUniqueName = 'shopy_notifications_bg_sync';
const String _bgSyncTaskName = 'shopyNotificationsSync';
const String _lastSyncIsoKey = 'app_notifications_last_sync_iso';
const String _shownNotifIdsKey = 'app_notifications_shown_ids';
const String _notifPrefsKey = 'app_notifications_category_prefs_v1';

/// Top-level background handler required by firebase_messaging when the app is
/// terminated or in the background.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    WidgetsFlutterBinding.ensureInitialized();
    DartPluginRegistrant.ensureInitialized();
  } catch (_) {}
  try {
    await dotenv.load(fileName: '.env');
  } catch (_) {}
  await PushNotificationService.initializeFirebaseIfConfigured();

  // If the server sent a data-only push while the app is terminated/background,
  // render a high-priority local OS notification so the user never misses it.
  if (message.notification == null && message.data.isNotEmpty) {
    final title = (message.data['title'] as String?)?.trim() ?? '';
    final body = (message.data['body'] as String?)?.trim() ?? '';
    if (title.isNotEmpty || body.isNotEmpty) {
      await PushNotificationService.instance.showLocalNotification(
        id:
            (message.data['notification_id'] as String?) ??
            message.messageId ??
            'bg_${DateTime.now().millisecondsSinceEpoch}',
        title: title.isEmpty ? 'Inshow' : title,
        body: body,
        data: Map<String, dynamic>.from(message.data),
      );
    }
  }
}

/// Top-level Workmanager entry point for Android background notification sync
/// and closed-app test notifications.
@pragma('vm:entry-point')
void pushNotificationsBackgroundDispatcher() {
  Workmanager().executeTask((taskName, inputData) async {
    try {
      WidgetsFlutterBinding.ensureInitialized();
      DartPluginRegistrant.ensureInitialized();
    } catch (_) {}

    if (taskName != _bgSyncTaskName) return true;
    try {
      await dotenv.load(fileName: '.env');
    } catch (_) {}

    try {
      try {
        Supabase.instance.client;
      } catch (_) {
        await SupabaseConfig.initialize();
      }
      final client = Supabase.instance.client;
      final user = client.auth.currentUser;
      if (user == null) return true;

      // Flush any encrypted offline actions queued while offline
      try {
        await LocalDatabase.instance.initialize();
        await NetworkMonitorService.instance.initialize();
        await OfflineSyncEngine.instance.syncPendingActions();
      } catch (_) {}

      final prefs = await SharedPreferences.getInstance();
      final enabled = prefs.getBool('app_push_notifications_enabled') ?? true;
      if (!enabled) return true;

      await PushNotificationService.instance.initialize(
        registerBackgroundWorker: false,
      );
      await PushNotificationService.instance.checkAndNotifyMissed(
        client,
        userId: user.id,
        prefs: prefs,
      );
    } catch (_) {}
    return true;
  });
}

/// Coordinates FCM remote push notifications, native iOS APNs fallback,
/// local OS notification banners, runtime permission prompts (iOS & Android 13+),
/// Supabase Realtime foreground alerts, and Workmanager fallback sync.
class PushNotificationService {
  PushNotificationService._();

  static final PushNotificationService instance = PushNotificationService._();

  static const String androidChannelId = 'shopy_notifications';
  static const String androidChannelName = 'إشعارات Inshow';
  static const String androidChannelDescription =
      'تنبيهات الطلبات والعروض وإشعارات المتاجر والإدارة';

  static const MethodChannel _apnsChannel = MethodChannel('fashion/apns');

  final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();

  bool _initialized = false;
  bool _firebaseReady = false;
  bool _apnsListenerRegistered = false;
  bool _workmanagerInitialized = false;
  String? _currentToken;
  String? _lastSyncedUserId;
  bool _lastSyncedEnabled = true;
  NotificationPreferences _preferences = const NotificationPreferences();

  final Set<String> _recentlyDisplayedIds = <String>{};

  StreamSubscription<RemoteMessage>? _onMessageSub;
  StreamSubscription<RemoteMessage>? _onOpenedSub;
  StreamSubscription<String>? _onTokenRefreshSub;
  RealtimeChannel? _realtimeChannel;

  final StreamController<Map<String, dynamic>> _tapController =
      StreamController<Map<String, dynamic>>.broadcast();
  final StreamController<void> _incomingRefreshController =
      StreamController<void>.broadcast();
  final StreamController<InAppNotificationAlert> _inAppAlertController =
      StreamController<InAppNotificationAlert>.broadcast();
  Map<String, dynamic>? _pendingLaunchTap;

  Stream<Map<String, dynamic>> get onNotificationTap => _tapController.stream;
  Stream<void> get onIncomingNotification => _incomingRefreshController.stream;
  Stream<InAppNotificationAlert> get onInAppAlert =>
      _inAppAlertController.stream;
  NotificationPreferences get currentPreferences => _preferences;

  /// Consumes any notification tap that cold-launched the app from a
  /// terminated state before the router/auth session finished initializing.
  Map<String, dynamic>? consumePendingLaunchTap() {
    final data = _pendingLaunchTap;
    _pendingLaunchTap = null;
    return data;
  }

  void _emitTap(Map<String, dynamic> data) {
    _pendingLaunchTap = data;
    _tapController.add(data);
  }

  bool get isFirebaseReady => _firebaseReady;
  String? get currentToken => _currentToken;

  static String get currentPlatformName {
    if (kIsWeb) return 'web';
    switch (defaultTargetPlatform) {
      case TargetPlatform.iOS:
        return 'ios';
      case TargetPlatform.android:
        return 'android';
      default:
        return 'android';
    }
  }

  /// Reads optional FirebaseOptions from `.env` so both Android & iOS can
  /// initialize FCM cleanly without requiring native config files in git.
  static FirebaseOptions? firebaseOptionsFromEnv() {
    if (!dotenv.isInitialized) return null;
    final env = dotenv.env;
    final projectId = (env['FIREBASE_PROJECT_ID'] ?? '').trim();
    final senderId = (env['FIREBASE_MESSAGING_SENDER_ID'] ?? '').trim();
    if (projectId.isEmpty || senderId.isEmpty) return null;

    final storageBucket = (env['FIREBASE_STORAGE_BUCKET'] ?? '').trim();
    final bucket = storageBucket.isEmpty ? null : storageBucket;

    if (kIsWeb) {
      final apiKey = (env['FIREBASE_WEB_API_KEY'] ?? '').trim();
      final appId = (env['FIREBASE_WEB_APP_ID'] ?? '').trim();
      if (apiKey.isEmpty || appId.isEmpty) return null;
      return FirebaseOptions(
        apiKey: apiKey,
        appId: appId,
        messagingSenderId: senderId,
        projectId: projectId,
        storageBucket: bucket,
        authDomain: (env['FIREBASE_AUTH_DOMAIN'] ?? '').trim().isEmpty
            ? null
            : env['FIREBASE_AUTH_DOMAIN']!.trim(),
      );
    }

    if (defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.macOS) {
      final apiKey = (env['FIREBASE_IOS_API_KEY'] ?? '').trim();
      final appId = (env['FIREBASE_IOS_APP_ID'] ?? '').trim();
      if (apiKey.isEmpty || appId.isEmpty) return null;
      final bundleId = (env['FIREBASE_IOS_BUNDLE_ID'] ?? '').trim();
      return FirebaseOptions(
        apiKey: apiKey,
        appId: appId,
        messagingSenderId: senderId,
        projectId: projectId,
        storageBucket: bucket,
        iosBundleId: bundleId.isEmpty
            ? 'com.example.fashionMarketplace'
            : bundleId,
      );
    }

    final apiKey = (env['FIREBASE_ANDROID_API_KEY'] ?? '').trim();
    final appId = (env['FIREBASE_ANDROID_APP_ID'] ?? '').trim();
    if (apiKey.isEmpty || appId.isEmpty) return null;
    return FirebaseOptions(
      apiKey: apiKey,
      appId: appId,
      messagingSenderId: senderId,
      projectId: projectId,
      storageBucket: bucket,
    );
  }

  /// Initializes Firebase Core if env options or native GoogleService files are present.
  static Future<bool> initializeFirebaseIfConfigured() async {
    try {
      if (Firebase.apps.isNotEmpty) return true;
      final options = firebaseOptionsFromEnv();
      if (options != null) {
        try {
          await Firebase.initializeApp(options: options);
          return true;
        } on FirebaseException catch (e) {
          if (e.code == 'duplicate-app') return true;
          // Fall through to native default initialization (google-services.json / GoogleService-Info.plist)
        }
      }
      await Firebase.initializeApp();
      return true;
    } on FirebaseException catch (e) {
      return e.code == 'duplicate-app' || Firebase.apps.isNotEmpty;
    } catch (_) {
      return Firebase.apps.isNotEmpty;
    }
  }

  Future<void> initialize({bool registerBackgroundWorker = true}) async {
    if (_initialized) return;
    _initialized = true;

    await _initializeLocalPlugin();

    _firebaseReady = await initializeFirebaseIfConfigured();
    if (_firebaseReady) {
      await _setupFirebaseMessagingListeners();
    } else {
      _setupApnsBridge();
    }

    if (registerBackgroundWorker &&
        !_firebaseReady &&
        !kIsWeb &&
        defaultTargetPlatform == TargetPlatform.android) {
      await _initializeAndroidBackgroundWorker();
    }
  }

  Future<void> _initializeLocalPlugin() async {
    if (kIsWeb) return;
    try {
      const androidSettings = AndroidInitializationSettings(
        '@mipmap/ic_launcher',
      );
      const darwinSettings = DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
        defaultPresentAlert: true,
        defaultPresentBanner: true,
        defaultPresentList: true,
        defaultPresentSound: true,
        defaultPresentBadge: true,
      );
      const initSettings = InitializationSettings(
        android: androidSettings,
        iOS: darwinSettings,
        macOS: darwinSettings,
      );

      await _localNotifications.initialize(
        settings: initSettings,
        onDidReceiveNotificationResponse: (NotificationResponse response) {
          final payload = response.payload;
          if (payload == null || payload.isEmpty) {
            _emitTap(const <String, dynamic>{});
            return;
          }
          try {
            final decoded = jsonDecode(payload);
            if (decoded is Map) {
              _emitTap(Map<String, dynamic>.from(decoded));
              return;
            }
          } catch (_) {}
          _emitTap(<String, dynamic>{'payload': payload});
        },
      );

      if (defaultTargetPlatform == TargetPlatform.android) {
        final androidPlugin = _localNotifications
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >();
        await androidPlugin?.createNotificationChannel(
          const AndroidNotificationChannel(
            androidChannelId,
            androidChannelName,
            description: androidChannelDescription,
            importance: Importance.max,
            playSound: true,
            enableVibration: true,
          ),
        );
        for (final category in NotificationCategory.values) {
          await androidPlugin?.createNotificationChannel(
            AndroidNotificationChannel(
              category.androidChannelId,
              category.channelName,
              description: category.channelDescription,
              importance: category == NotificationCategory.orders
                  ? Importance.max
                  : Importance.high,
              playSound: true,
              enableVibration: true,
            ),
          );
        }
      }

      final launchDetails = await _localNotifications
          .getNotificationAppLaunchDetails();
      final launchPayload = launchDetails?.notificationResponse?.payload;
      if (launchDetails?.didNotificationLaunchApp == true) {
        if (launchPayload != null && launchPayload.isNotEmpty) {
          try {
            final decoded = jsonDecode(launchPayload);
            if (decoded is Map) {
              _emitTap(Map<String, dynamic>.from(decoded));
            }
          } catch (_) {
            _emitTap(<String, dynamic>{'payload': launchPayload});
          }
        } else {
          _emitTap(const <String, dynamic>{});
        }
      }
    } catch (_) {}
  }

  void _setupApnsBridge() {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) return;
    if (_apnsListenerRegistered) return;
    _apnsListenerRegistered = true;

    _apnsChannel.setMethodCallHandler((call) async {
      if (call.method == 'onToken' && call.arguments is String) {
        final token = (call.arguments as String).trim();
        if (token.isNotEmpty && !_firebaseReady) {
          _currentToken = token;
          if (_lastSyncedUserId != null) {
            try {
              await _registerTokenRpc(
                Supabase.instance.client,
                token: token,
                enabled: _lastSyncedEnabled,
              );
            } catch (_) {}
          }
        }
      } else if (call.method == 'onMessage') {
        _incomingRefreshController.add(null);
      }
    });
  }

  Future<void> _setupFirebaseMessagingListeners() async {
    try {
      final messaging = FirebaseMessaging.instance;
      await messaging.setAutoInitEnabled(true);

      if (!kIsWeb &&
          (defaultTargetPlatform == TargetPlatform.iOS ||
              defaultTargetPlatform == TargetPlatform.macOS)) {
        await messaging.setForegroundNotificationPresentationOptions(
          alert: true,
          badge: true,
          sound: true,
        );
      }

      await _onMessageSub?.cancel();
      _onMessageSub = FirebaseMessaging.onMessage.listen((message) {
        _incomingRefreshController.add(null);
        final title = message.notification?.title ??
            (message.data['title'] as String?) ??
            'Inshow';
        final body = message.notification?.body ??
            (message.data['body'] as String?) ??
            '';
        final notifId =
            (message.data['notification_id'] as String?) ??
            message.messageId ??
            '${title}_${body}_${DateTime.now().millisecondsSinceEpoch}';
        final data = Map<String, dynamic>.from(message.data);
        final category = NotificationCategory.resolve(
          explicitCategory: data['category']?.toString(),
          eventType: data['event_type']?.toString(),
          senderRole: data['sender_role']?.toString(),
          audience: data['audience']?.toString(),
          title: title,
        );

        final isTestPush = data['event_type']?.toString() == 'test_push';
        if (!isTestPush && !_preferences.isCategoryEnabled(category)) {
          _rememberDisplayedId(notifId);
          return;
        }

        if (_recentlyDisplayedIds.contains(notifId)) return;
        _rememberDisplayedId(notifId);
        unawaited(_persistShownId(notifId));

        if (!_inAppAlertController.isClosed &&
            (title.trim().isNotEmpty || body.trim().isNotEmpty)) {
          _inAppAlertController.add(
            InAppNotificationAlert(
              id: notifId,
              title: title,
              body: body,
              category: category,
              data: data,
              imageUrl: (data['image_url'] as String?)?.trim(),
            ),
          );
        }

        if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
          unawaited(
            showLocalNotification(
              id: notifId,
              title: title,
              body: body,
              data: data,
              category: category,
              skipDedupeCheck: true,
            ),
          );
        }
      });

      await _onOpenedSub?.cancel();
      _onOpenedSub = FirebaseMessaging.onMessageOpenedApp.listen((message) {
        _emitTap(Map<String, dynamic>.from(message.data));
      });

      await _onTokenRefreshSub?.cancel();
      _onTokenRefreshSub = messaging.onTokenRefresh.listen((newToken) {
        _currentToken = newToken;
        if (_lastSyncedUserId != null) {
          try {
            unawaited(
              _registerTokenRpc(
                Supabase.instance.client,
                token: newToken,
                enabled: _lastSyncedEnabled,
              ),
            );
          } catch (_) {}
        }
      });

      final initialMessage = await messaging.getInitialMessage();
      if (initialMessage != null) {
        _emitTap(Map<String, dynamic>.from(initialMessage.data));
      }
    } catch (_) {}
  }

  Future<void> _initializeAndroidBackgroundWorker() async {
    if (_workmanagerInitialized) return;
    try {
      await Workmanager().initialize(pushNotificationsBackgroundDispatcher);
      _workmanagerInitialized = true;
    } catch (_) {}
  }

  Future<void> ensureBackgroundSyncScheduled({required bool enabled}) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    if (_firebaseReady) {
      await cancelBackgroundSync();
      return;
    }
    await _initializeAndroidBackgroundWorker();
    if (!_workmanagerInitialized) return;
    try {
      if (!enabled) {
        await Workmanager().cancelByUniqueName(_bgSyncUniqueName);
        return;
      }
      await Workmanager().registerPeriodicTask(
        _bgSyncUniqueName,
        _bgSyncTaskName,
        frequency: const Duration(minutes: 15),
        existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
        constraints: Constraints(networkType: NetworkType.connected),
      );
    } catch (_) {}
  }

  Future<void> cancelBackgroundSync() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await Workmanager().cancelByUniqueName(_bgSyncUniqueName);
    } catch (_) {}
  }

  void _rememberDisplayedId(String id) {
    if (id.isEmpty) return;
    _recentlyDisplayedIds.add(id);
    if (_recentlyDisplayedIds.length > 100) {
      _recentlyDisplayedIds.remove(_recentlyDisplayedIds.first);
    }
  }

  /// Checks current OS permission without triggering a user prompt.
  Future<PushPermissionStatus> checkPermissionStatus() async {
    if (kIsWeb) {
      if (_firebaseReady) {
        try {
          final settings = await FirebaseMessaging.instance
              .getNotificationSettings();
          return _mapAuthorizationStatus(settings.authorizationStatus);
        } catch (_) {}
      }
      return PushPermissionStatus.unknown;
    }

    try {
      if (defaultTargetPlatform == TargetPlatform.android) {
        final androidPlugin = _localNotifications
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >();
        final enabled = await androidPlugin?.areNotificationsEnabled();
        if (enabled == true) return PushPermissionStatus.granted;
        if (enabled == false) return PushPermissionStatus.denied;
      }

      if (defaultTargetPlatform == TargetPlatform.iOS) {
        final iosPlugin = _localNotifications
            .resolvePlatformSpecificImplementation<
              IOSFlutterLocalNotificationsPlugin
            >();
        final options = await iosPlugin?.checkPermissions();
        if (options != null) {
          if (options.isEnabled) return PushPermissionStatus.granted;
          if (options.isProvisionalEnabled) {
            return PushPermissionStatus.provisional;
          }
          return PushPermissionStatus.denied;
        }
      }

      if (_firebaseReady) {
        final settings = await FirebaseMessaging.instance
            .getNotificationSettings();
        return _mapAuthorizationStatus(settings.authorizationStatus);
      }
    } catch (_) {}

    return PushPermissionStatus.unknown;
  }

  /// Requests OS notification permission on Android 13+ and iOS.
  Future<PushPermissionStatus> requestPermissions() async {
    await initialize();

    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        final androidPlugin = _localNotifications
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >();
        final granted = await androidPlugin?.requestNotificationsPermission();
        if (granted == true) {
          if (_firebaseReady) {
            await FirebaseMessaging.instance.requestPermission();
          }
          return PushPermissionStatus.granted;
        }
        final alreadyEnabled = await androidPlugin?.areNotificationsEnabled();
        if (alreadyEnabled == true) return PushPermissionStatus.granted;
        return PushPermissionStatus.denied;
      } catch (_) {}
    }

    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
      try {
        if (_firebaseReady) {
          final settings = await FirebaseMessaging.instance.requestPermission(
            alert: true,
            badge: true,
            sound: true,
            provisional: false,
          );
          final mapped = _mapAuthorizationStatus(settings.authorizationStatus);
          if (mapped.isGranted) return mapped;
        }

        final iosPlugin = _localNotifications
            .resolvePlatformSpecificImplementation<
              IOSFlutterLocalNotificationsPlugin
            >();
        final granted = await iosPlugin?.requestPermissions(
          alert: true,
          badge: true,
          sound: true,
        );
        if (granted == true) {
          try {
            await _apnsChannel.invokeMethod<void>('register');
          } catch (_) {}
          return PushPermissionStatus.granted;
        }
        return PushPermissionStatus.denied;
      } catch (_) {}
    }

    if (_firebaseReady) {
      try {
        final settings = await FirebaseMessaging.instance.requestPermission(
          alert: true,
          badge: true,
          sound: true,
        );
        return _mapAuthorizationStatus(settings.authorizationStatus);
      } catch (_) {}
    }

    return PushPermissionStatus.unknown;
  }

  PushPermissionStatus _mapAuthorizationStatus(AuthorizationStatus status) {
    switch (status) {
      case AuthorizationStatus.authorized:
        return PushPermissionStatus.granted;
      case AuthorizationStatus.provisional:
        return PushPermissionStatus.provisional;
      case AuthorizationStatus.denied:
        return PushPermissionStatus.denied;
      case AuthorizationStatus.deniedPermanently:
        return PushPermissionStatus.permanentlyDenied;
      case AuthorizationStatus.notDetermined:
        return PushPermissionStatus.unknown;
    }
  }

  /// Displays a local OS notification banner unless this notification ID was
  /// already displayed recently.
  Future<void> showLocalNotification({
    required String id,
    required String title,
    required String body,
    Map<String, dynamic>? data,
    NotificationCategory? category,
    bool skipDedupeCheck = false,
  }) async {
    if (kIsWeb) return;
    if (title.trim().isEmpty && body.trim().isEmpty) return;
    if (!skipDedupeCheck &&
        id.isNotEmpty &&
        _recentlyDisplayedIds.contains(id)) {
      return;
    }
    _rememberDisplayedId(id);
    unawaited(_persistShownId(id));

    await initialize(registerBackgroundWorker: false);

    final resolvedCategory =
        category ??
        NotificationCategory.resolve(
          explicitCategory: data?['category']?.toString(),
          eventType: data?['event_type']?.toString(),
          senderRole: data?['sender_role']?.toString(),
          audience: data?['audience']?.toString(),
          title: title,
        );

    final androidDetails = AndroidNotificationDetails(
      resolvedCategory.androidChannelId,
      resolvedCategory.channelName,
      channelDescription: resolvedCategory.channelDescription,
      importance: resolvedCategory == NotificationCategory.orders
          ? Importance.max
          : Importance.high,
      priority: resolvedCategory == NotificationCategory.orders
          ? Priority.max
          : Priority.high,
      playSound: true,
      enableVibration: true,
      icon: '@mipmap/ic_launcher',
      styleInformation: BigTextStyleInformation(
        body,
        contentTitle: title,
        summaryText: resolvedCategory.shortLabel,
      ),
    );
    final darwinDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBanner: true,
      presentList: true,
      presentBadge: true,
      presentSound: true,
      threadIdentifier: resolvedCategory.key,
    );
    final details = NotificationDetails(
      android: androidDetails,
      iOS: darwinDetails,
      macOS: darwinDetails,
    );

    final numericId = id.isEmpty
        ? DateTime.now().millisecondsSinceEpoch & 0x7fffffff
        : id.hashCode & 0x7fffffff;

    try {
      await _localNotifications.show(
        id: numericId,
        title: title,
        body: body,
        notificationDetails: details,
        payload: data == null ? null : jsonEncode(data),
      );
    } catch (_) {}
  }

  Future<void> _persistShownId(String id) async {
    final userId = _lastSyncedUserId;
    if (userId == null || id.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = '${_shownNotifIdsKey}_$userId';
      final list = prefs.getStringList(key) ?? <String>[];
      if (list.contains(id)) return;
      list.add(id);
      if (list.length > 120) {
        list.removeRange(0, list.length - 120);
      }
      await prefs.setStringList(key, list);
    } catch (_) {}
  }

  /// Loads per-category notification preferences from local cache & Supabase.
  Future<NotificationPreferences> loadNotificationPreferences(
    SupabaseClient? client, {
    required String userId,
  }) async {
    NotificationPreferences resolved = _preferences;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('${_notifPrefsKey}_$userId');
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          resolved = NotificationPreferences.fromMap(
            Map<String, dynamic>.from(decoded),
          );
          _preferences = resolved;
        }
      }
    } catch (_) {}

    if (client != null && NetworkMonitorService.instance.isOnline) {
      try {
        final data = await client
            .rpc('get_my_notification_preferences')
            .timeout(const Duration(seconds: 6));
        if (data is Map) {
          resolved = NotificationPreferences.fromMap(
            Map<String, dynamic>.from(data),
          );
          _preferences = resolved;
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString(
            '${_notifPrefsKey}_$userId',
            jsonEncode(resolved.toJson()),
          );
        }
      } catch (_) {
        // Graceful fallback before migration 038 is deployed.
      }
    }
    return resolved;
  }

  /// Persists per-category notification preferences locally and syncs to Supabase.
  Future<void> saveNotificationPreferences(
    SupabaseClient? client, {
    required String userId,
    required NotificationPreferences preferences,
  }) async {
    _preferences = preferences;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        '${_notifPrefsKey}_$userId',
        jsonEncode(preferences.toJson()),
      );
    } catch (_) {}

    if (client != null && NetworkMonitorService.instance.isOnline) {
      try {
        await client
            .rpc(
              'update_my_notification_preferences',
              params: preferences.toRpcParams(),
            )
            .timeout(const Duration(seconds: 6));
      } catch (_) {}
    }
  }

  /// Fetches the FCM token (or native iOS APNs token if FCM is not configured)
  /// and upserts it into Supabase.
  Future<String?> syncTokenWithSupabase(
    SupabaseClient client, {
    required String userId,
    required bool enabled,
  }) async {
    _lastSyncedUserId = userId;
    _lastSyncedEnabled = enabled;

    await initialize();

    if (_firebaseReady) {
      try {
        if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
          await FirebaseMessaging.instance.getAPNSToken();
        }
        final token = await FirebaseMessaging.instance.getToken();
        if (token == null || token.trim().isEmpty) return null;
        _currentToken = token;
        await _registerTokenRpc(client, token: token, enabled: enabled);
        debugPrint('[PushNotificationService] FCM token synced successfully.');
        return token;
      } catch (_) {
        return null;
      }
    }

    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
      try {
        await _apnsChannel.invokeMethod<void>('register');
        final token = (await _apnsChannel.invokeMethod<String>('getToken'))
            ?.trim();
        if (token == null || token.isEmpty) return null;
        _currentToken = token;
        await _registerTokenRpc(client, token: token, enabled: enabled);
        return token;
      } catch (_) {}
    }

    return null;
  }

  Future<void> _registerTokenRpc(
    SupabaseClient client, {
    required String token,
    required bool enabled,
  }) async {
    await client.rpc(
      'register_push_token',
      params: {
        'p_token': token,
        'p_platform': currentPlatformName,
        'p_enabled': enabled,
      },
    );
  }

  Future<void> setNotificationsEnabledOnServer(
    SupabaseClient client, {
    required bool enabled,
  }) async {
    _lastSyncedEnabled = enabled;
    try {
      await client.rpc(
        'set_push_notifications_enabled',
        params: {'p_enabled': enabled, 'p_token': _currentToken},
      );
    } catch (_) {}
  }

  Future<void> unregisterToken(SupabaseClient client) async {
    final token = _currentToken;
    _lastSyncedUserId = null;
    await stopRealtimeListener(client);
    await cancelBackgroundSync();
    if (token == null || token.isEmpty) return;
    try {
      await client.rpc('unregister_push_token', params: {'p_token': token});
    } catch (_) {}
  }

  /// Dispatches a real FCM/APNs test push notification (with [delaySeconds]
  /// server-side delay via EdgeRuntime.waitUntil) so the user can close the
  /// app completely and receive the OS push notification on their device.
  Future<PushTestResult> sendTestClosedAppNotification(
    SupabaseClient? client, {
    int delaySeconds = 5,
  }) async {
    await initialize();
    final perm = await checkPermissionStatus();
    if (!perm.isGranted) {
      final requested = await requestPermissions();
      if (!requested.isGranted) {
        return const PushTestResult(
          ok: false,
          viaFcm: false,
          message: 'يرجى السماح بالإشعارات من إعدادات الجهاز لتصلك التنبيهات',
        );
      }
    }

    if (!_firebaseReady && _currentToken == null) {
      return const PushTestResult(
        ok: false,
        viaFcm: false,
        message:
            'خدمة FCM غير مربوطة بعد في التطبيق — أضف google-services.json أو مفاتيح Firebase في .env ثم أعد تشغيل التطبيق.',
      );
    }

    if (client == null) {
      return const PushTestResult(
        ok: false,
        viaFcm: false,
        message: 'يرجى تسجيل الدخول أولاً لاختبار إشعارات FCM.',
      );
    }

    final userId = client.auth.currentUser?.id;
    if (userId != null && _currentToken == null) {
      await syncTokenWithSupabase(client, userId: userId, enabled: true);
    }

    try {
      final response = await client.functions.invoke(
        'send-push-notification',
        body: <String, dynamic>{
          'action': 'test',
          'delay_seconds': delaySeconds,
          'title': 'إشعار تجريبي من Inshow 🔔',
          'body':
              'الإشعارات تعمل حتى عند إغلاق التطبيق — اضغط لفتح Inshow الآن!',
        },
      );
      final data = response.data is Map
          ? Map<String, dynamic>.from(response.data as Map)
          : const <String, dynamic>{};
      if (response.status >= 400 || data['ok'] == false) {
        final serverErr = (data['error'] as String?)?.trim();
        return PushTestResult(
          ok: false,
          viaFcm: true,
          message: (serverErr != null && serverErr.isNotEmpty)
              ? serverErr
              : 'تعذر إرسال إشعار FCM من الخادم.',
        );
      }
      return PushTestResult(
        ok: true,
        viaFcm: true,
        message:
            'تم جدولة إشعار FCM — أغلق التطبيق الآن، سيصلك خلال $delaySeconds ثوانٍ!',
      );
    } on FunctionException catch (e) {
      String? detail;
      if (e.details is Map) {
        detail = ((e.details as Map)['error'] as String?)?.trim();
      }
      return PushTestResult(
        ok: false,
        viaFcm: true,
        message: (detail != null && detail.isNotEmpty)
            ? detail
            : 'تعذر الاتصال بخدمة إشعارات FCM على الخادم.',
      );
    } catch (_) {
      return const PushTestResult(
        ok: false,
        viaFcm: true,
        message: 'تعذر إرسال إشعار FCM. تحقق من الاتصال بالإنترنت.',
      );
    }
  }

  /// Queries Supabase for newly created notifications since the last check
  /// and displays local OS banners for unseen items.
  Future<void> checkAndNotifyMissed(
    SupabaseClient client, {
    required String userId,
    String? role,
    SharedPreferences? prefs,
  }) async {
    try {
      final storage = prefs ?? await SharedPreferences.getInstance();
      final lastSyncIso = storage.getString('${_lastSyncIsoKey}_$userId');
      final shownList =
          storage.getStringList('${_shownNotifIdsKey}_$userId') ?? <String>[];
      final shownIds = shownList.toSet();
      final nowIso = DateTime.now().toUtc().toIso8601String();

      if (lastSyncIso == null || lastSyncIso.isEmpty) {
        await storage.setString('${_lastSyncIsoKey}_$userId', nowIso);
        return;
      }

      String resolvedRole = (role ?? '').trim().toLowerCase();
      if (resolvedRole.isEmpty) {
        try {
          final profile = await client
              .from('profiles')
              .select('role')
              .eq('id', userId)
              .maybeSingle();
          resolvedRole = (profile?['role']?.toString() ?? '').trim().toLowerCase();
        } catch (_) {}
      }

      final rows = await client
          .from('notifications')
          .select()
          .gt('created_at', lastSyncIso)
          .order('created_at', ascending: true)
          .limit(10);

      final list = rows as List;
      for (final raw in list) {
        final map = Map<String, dynamic>.from(raw as Map);
        final notif = AdminNotification.fromMap(map);
        final createdBy = map['created_by'] as String?;
        if (createdBy == userId ||
            shownIds.contains(notif.id) ||
            _recentlyDisplayedIds.contains(notif.id)) {
          continue;
        }
        if (resolvedRole.isNotEmpty &&
            !notif.isVisibleTo(role: resolvedRole, userId: userId)) {
          shownIds.add(notif.id);
          continue;
        }
        if (!_preferences.isCategoryEnabled(notif.category)) {
          shownIds.add(notif.id);
          continue;
        }

        shownIds.add(notif.id);
        final meta = map['metadata'] is Map
            ? Map<String, dynamic>.from(map['metadata'] as Map)
            : const <String, dynamic>{};
        await showLocalNotification(
          id: notif.id,
          title: notif.title,
          body: notif.body,
          category: notif.category,
          data: <String, dynamic>{
            'notification_id': notif.id,
            'audience': notif.audience,
            'category': notif.category.key,
            'sender_role': notif.senderRole,
            if (meta['route'] != null) 'route': meta['route'].toString(),
            if (meta['event_type'] != null)
              'event_type': meta['event_type'].toString(),
            if (meta['order_id'] != null)
              'order_id': meta['order_id'].toString(),
            if (meta['product_id'] != null)
              'product_id': meta['product_id'].toString(),
            if (meta['shop_id'] != null) 'shop_id': meta['shop_id'].toString(),
            if (meta['image_url'] != null)
              'image_url': meta['image_url'].toString(),
          },
        );
      }

      if (list.isNotEmpty) {
        _incomingRefreshController.add(null);
      }

      final trimmed = shownIds.toList();
      if (trimmed.length > 100) {
        trimmed.removeRange(0, trimmed.length - 100);
      }
      await storage.setStringList('${_shownNotifIdsKey}_$userId', trimmed);
      await storage.setString('${_lastSyncIsoKey}_$userId', nowIso);
    } catch (_) {}
  }

  /// Listens to new rows in `public.notifications` via Supabase Realtime so
  /// foreground banners and unread badges update instantaneously.
  void startRealtimeListener(
    SupabaseClient client, {
    required String userId,
    required String role,
    required bool showForegroundBanner,
  }) {
    unawaited(stopRealtimeListener(client));
    try {
      final channel = client.channel(
        'public:notifications:$userId:${DateTime.now().microsecondsSinceEpoch}',
      );
      channel
          .onPostgresChanges(
            event: PostgresChangeEvent.insert,
            schema: 'public',
            table: 'notifications',
            callback: (payload) {
              final row = payload.newRecord;
              if (row.isEmpty) return;
              final notif = AdminNotification.fromMap(
                Map<String, dynamic>.from(row),
              );

              final createdBy = row['created_by'] as String?;
              if (createdBy == userId) {
                _incomingRefreshController.add(null);
                return;
              }

              if (!notif.isVisibleTo(role: role, userId: userId)) {
                return;
              }

              _incomingRefreshController.add(null);

              if (showForegroundBanner &&
                  _preferences.isCategoryEnabled(notif.category) &&
                  !_recentlyDisplayedIds.contains(notif.id)) {
                final meta = row['metadata'] is Map
                    ? Map<String, dynamic>.from(row['metadata'] as Map)
                    : const <String, dynamic>{};
                final payloadData = <String, dynamic>{
                  'notification_id': notif.id,
                  'audience': notif.audience,
                  'category': notif.category.key,
                  'sender_role': notif.senderRole,
                  if (meta['route'] != null) 'route': meta['route'].toString(),
                  if (meta['event_type'] != null)
                    'event_type': meta['event_type'].toString(),
                  if (meta['order_id'] != null)
                    'order_id': meta['order_id'].toString(),
                  if (meta['product_id'] != null)
                    'product_id': meta['product_id'].toString(),
                  if (meta['shop_id'] != null)
                    'shop_id': meta['shop_id'].toString(),
                  if (meta['image_url'] != null)
                    'image_url': meta['image_url'].toString(),
                };
                _rememberDisplayedId(notif.id);
                unawaited(_persistShownId(notif.id));

                if (!_inAppAlertController.isClosed) {
                  _inAppAlertController.add(
                    InAppNotificationAlert(
                      id: notif.id,
                      title: notif.title,
                      body: notif.body,
                      category: notif.category,
                      data: payloadData,
                      imageUrl: notif.imageUrl,
                    ),
                  );
                }

                unawaited(
                  showLocalNotification(
                    id: notif.id,
                    title: notif.title,
                    body: notif.body,
                    category: notif.category,
                    data: payloadData,
                    skipDedupeCheck: true,
                  ),
                );
              }
            },
          )
          .subscribe();
      _realtimeChannel = channel;
    } catch (_) {}
  }

  Future<void> stopRealtimeListener(SupabaseClient client) async {
    final existing = _realtimeChannel;
    _realtimeChannel = null;
    if (existing != null) {
      try {
        await client.removeChannel(existing);
      } catch (_) {}
    }
  }
}
