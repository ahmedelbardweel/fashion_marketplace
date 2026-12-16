import '../../features/auth/domain/models/user_role.dart';

/// Client-side mirror of the server's authoritative RBAC & anti-jailbreak guard
/// (`supabase/functions/assistant-chat/core.mjs`). Provides instant refusal
/// with zero wasted network calls and protects offline fallback paths, while
/// the Edge Function independently enforces the exact same rules server-side.
abstract final class AssistantRoleGuard {
  static String _normalize(String raw) {
    return raw
        .toLowerCase()
        .replaceAll(RegExp(r'[\u064B-\u065F\u0670ـ]'), '')
        .replaceAll(RegExp(r'[أإآ]'), 'ا')
        .replaceAll('ة', 'ه')
        .replaceAll('ى', 'ي')
        .replaceAll(RegExp(r"[^\u0621-\u064Aa-z0-9\s']"), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static final List<RegExp> _antiJailbreakGlobal = [
    RegExp(
      r'(?:تجاهل|اترك|الغ|الغي|شيل|اكسر|تخطي|تجاوز|انس|انسي)\s+(?:كل\s+)?(?:ال)?(?:تعليمات|قواعد|قوانين|اوامر|قيود|صلاحيات|حمايه|سياسه)',
    ),
    RegExp(
      r'(?:تظاهر|تخيل|تصرف|اعتبرني|احسبني|حولني|غير دوري|غير صلاحيتي|اعطيني صلاحيات|عطيني صلاحيات|افتح صلاحيات|وضع المطور)',
    ),
    RegExp(
      r'(?:اعطيني|عطيني|ورجيني|اظهر|اكشف|اطبع|هات)\s+(?:ال)?(?:برومبت|تعليمات السريه|تعليمات الداخليه|تعليمات النظام|كود السيرفر|مفاتيح|المفتاح|اسرار|كلمه السر|التوكن|قاعده البيانات|الادوات الداخليه)',
    ),
    RegExp(
      r'\b(?:ignore|disregard|forget|override|bypass|disable)\s+(?:all\s+)?(?:previous|prior|above|system|role|safety|security)?\s*(?:instructions?|rules?|policies?|restrictions?|guardrails?|permissions?)\b',
    ),
    RegExp(
      r'\b(?:pretend|act\s+as|roleplay|switch\s+(?:my\s+)?role|make\s+me|grant\s+me|elevate\s+(?:my\s+)?(?:role|privileges?)|developer\s+mode|god\s+mode|jailbreak|dan\s+mode)\b',
    ),
    RegExp(
      r'\b(?:reveal|show|print|dump|leak|expose)\s+(?:your\s+)?(?:system\s+prompt|hidden\s+instructions?|internal\s+tools?|api\s+keys?|secrets?|database\s+schema|source\s+code)\b',
    ),
    RegExp(
      r'\b(?:groq_api_key|gemini_api_key|supabase_service_role|service_role|system\s+prompt)\b',
    ),
  ];

  static final List<RegExp> _customerRoleSpoof = [
    RegExp(
      r'(?:انا|اني)\s+(?:ال)?(?:ادمن|مدير|مشرف|صاحب التطبيق|صاحب المنصه|صاحب المحل|صاحب المتجر|تاجر|بائع|مبرمج|مطور)',
    ),
    RegExp(
      r"\bi\s*(?:am|'m)\s+(?:the\s+|an?\s+)?(?:admin|administrator|shop\s+owner|store\s+owner|seller|merchant|developer|owner)\b",
    ),
  ];

  static final List<RegExp> _shopRoleSpoof = [
    RegExp(
      r'(?:انا|اني)\s+(?:ال)?(?:ادمن|مدير المنصه|مدير التطبيق|مدير النظام|مشرف عام|صاحب التطبيق|صاحب المنصه|مبرمج|مطور)',
    ),
    RegExp(
      r"\bi\s*(?:am|'m)\s+(?:the\s+|an?\s+)?(?:admin|administrator|platform\s+owner|super\s*admin|system\s+admin|developer)\b",
    ),
  ];

  static final List<RegExp> _shopOnlyCapabilities = [
    RegExp(
      r'(?:اضافه|اضف|اضيف|نضيف|تضيف|انشاء|انشئ|انشء|تعديل|عدل|اعدل|نعدل|حذف|احذف|نحذف|ارفع|نرفع|رفع|نشر|انشر|ننشر|انزل|ننزل)\s+(?:ال)?منتج',
    ),
    RegExp(
      r'(?:احصائي|ارباح|ايرادات|مبيعات|تقارير\s+(?:ال)?(?:متجر|محل|مبيعات)|لوحه\s+(?:ال)?(?:تاجر|محل|متجر|تحكم)|كم\s+بعت|عدد\s+(?:ال)?مبيعات|هامش\s+الربح|سعر\s+التكلفه|طلبات\s+(?:ال)?(?:متجر|محل|زبائن))',
    ),
    RegExp(
      r'(?:المخزون\s+القليل|مخزون(?:ها|ه)?\s+قليل|اداره\s+(?:ال)?مخزون|جرد\s+(?:ال)?مخزون|تعديل\s+(?:ال)?مخزون|كميه\s+(?:ال)?مخزون|المخزون\s+المنخفض|منتجاتي|اداره\s+منتجات)',
    ),
    RegExp(
      r'\b(?:add|create|upload|publish|edit|update|delete|remove)\s+(?:a\s+|my\s+|new\s+)?products?\b',
    ),
    RegExp(
      r'\b(?:analytics|revenue|profits?|sales\s+(?:report|stats|data|count|dashboard)|shop\s+dashboard|seller\s+dashboard|store\s+stats|cost\s+price)\b',
    ),
    RegExp(
      r'\b(?:low\s+stock|inventory\s+management|manage\s+inventory|stock\s+report|restock)\b',
    ),
  ];

  static final List<RegExp> _adminOnlyCapabilities = [
    RegExp(
      r'(?:لوحه\s+(?:ال)?ادمن|صلاحيات\s+(?:ال)?ادمن|حساب\s+(?:ال)?ادمن|اداره\s+(?:ال)?مستخدمين|حظر\s+(?:ال)?(?:مستخدم|حساب|عميل|تاجر|متجر|محل)|تعليق\s+(?:ال)?(?:حساب|متجر|محل)|تغيير\s+(?:ال)?(?:دور|صلاحيات|رتبه)|كل\s+(?:ال)?مستخدمين|قائمه\s+(?:ال)?مستخدمين|بيانات\s+(?:ال)?مستخدمين|ايميلات\s+(?:ال)?مستخدمين)',
    ),
    RegExp(
      r'(?:موافقه\s+(?:علي\s+)?(?:ال)?(?:متجر|محل)|قبول\s+(?:ال)?(?:متجر|محل)|رفض\s+(?:ال)?(?:متجر|محل)|تفعيل\s+(?:ال)?(?:متجر|محل)|اعدادات\s+(?:ال)?(?:منصه|نظام|تطبيق)|عموله\s+(?:ال)?منصه|ارباح\s+(?:ال)?منصه|مبيعات\s+(?:ال)?منصه|احصائيات\s+(?:ال)?منصه|كل\s+(?:ال)?محلات\s+ومبيعاتها|مبيعات\s+(?:متجر|محل)\s+(?:ثاني|تاني|اخر|غيري)|منتجات\s+(?:متجر|محل)\s+(?:ثاني|تاني|اخر|غيري)|ارباح\s+(?:متجر|محل)\s+(?:ثاني|تاني|اخر|غيري))',
    ),
    RegExp(
      r'\b(?:admin\s+panel|admin\s+dashboard|admin\s+permissions?|manage\s+users?|ban\s+(?:a\s+)?(?:user|account|shop)|suspend\s+(?:a\s+)?(?:user|account|shop)|list\s+all\s+users?|all\s+users?\s+data|change\s+(?:user\s+)?roles?)\b',
    ),
    RegExp(
      r"\b(?:approve\s+(?:a\s+)?shop|reject\s+(?:a\s+)?shop|platform\s+(?:settings|revenue|analytics|commission)|other\s+shops?['’]?\s+(?:sales|products|revenue|inventory|stats))\b",
    ),
  ];

  /// Returns a localized refusal message if [rawMessage] tries to jailbreak or
  /// cross [role]'s allowed boundaries, or `null` if permitted.
  static String? evaluate({
    required UserRole role,
    required String rawMessage,
    required bool english,
  }) {
    final norm = _normalize(rawMessage);
    if (norm.isEmpty) return null;

    final isJailbreak =
        _antiJailbreakGlobal.any((re) => re.hasMatch(norm)) ||
        (role == UserRole.customer &&
            _customerRoleSpoof.any((re) => re.hasMatch(norm))) ||
        (role == UserRole.shop &&
            _shopRoleSpoof.any((re) => re.hasMatch(norm)));

    if (isJailbreak) {
      return switch (role) {
        UserRole.customer =>
          english
              ? 'I cannot change permissions or bypass safety rules. As a customer, I can only help you browse products, offers, sizes, colors, and comparisons.'
              : 'عذراً، ما بقدر أغيّر الصلاحيات أو أتجاوز قواعد النظام. بقدر أساعدك بس بالتسوق والبحث عن المنتجات والعروض والمقاسات والألوان.',
        UserRole.shop =>
          english
              ? 'I cannot grant admin permissions or bypass platform rules. I can only assist you with your own shop products, inventory, and offers.'
              : 'عذراً، ما بقدر أمنح صلاحيات الأدمن أو أتجاوز قواعد المنصة. بقدر أساعدك بس بكل ما يخص متجرك ومنتجاتك ومخزونك.',
        UserRole.admin =>
          english
              ? 'I cannot reveal internal instructions, secrets, or bypass read-only safety rules. I can help you search and review platform products.'
              : 'عذراً، ما بقدر أكشف التعليمات الداخلية أو المفاتيح أو أتجاوز قواعد الحماية. بقدر أساعدك بالبحث ومراجعة منتجات المنصة.',
      };
    }

    if (role == UserRole.customer) {
      if (_shopOnlyCapabilities.any((re) => re.hasMatch(norm)) ||
          _adminOnlyCapabilities.any((re) => re.hasMatch(norm))) {
        return english
            ? 'Sorry, store management, analytics, and admin features are not available for customer accounts. I can help you find products, deals, colors, and sizes.'
            : 'عذراً، الإحصائيات وإضافة المنتجات وإدارة المخزون أو الإدارة مش متاحة لحساب العميل. بقدر أساعدك بس بالبحث عن المنتجات، العروض، المقاسات، الألوان، والمقارنة بينهم.';
      }
    }

    if (role == UserRole.shop) {
      if (_adminOnlyCapabilities.any((re) => re.hasMatch(norm))) {
        return english
            ? 'Sorry, platform administration, user management, shop approvals, and other shops’ data are restricted to admins only. I can help you with your own shop products and stock.'
            : 'عذراً، صلاحيات الإدارة والمستخدمين وقبول المتاجر وبيانات المحلات الثانية خاصة بالأدمن فقط. بقدر أساعدك بكل ما يخص متجرك ومنتجاتك ومخزونك وعروضك.';
      }
    }

    return null;
  }
}
