import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../l10n/app_translations.dart';
import '../utils/app_haptics.dart';

String _label(String ar, String en) => AppLang.isEn ? en : ar;

class HapticSettingsRow extends StatelessWidget {
  const HapticSettingsRow({super.key});
  @override
  Widget build(BuildContext context) {
    if (kIsWeb ||
        ![
          TargetPlatform.android,
          TargetPlatform.iOS,
        ].contains(defaultTargetPlatform)) {
      return const SizedBox.shrink();
    }
    return ValueListenableBuilder<int>(
      valueListenable: AppHaptics.revision,
      builder: (context, _, child) => ListTile(
        leading: const Icon(Icons.vibration_rounded),
        title: Text(_label('الاهتزازات التفاعلية', 'Touch feedback')),
        trailing: const Icon(Icons.chevron_right_rounded),
        subtitle: Text(
          AppHaptics.enabled
              ? _strength(AppHaptics.strength)
              : _label('متوقفة', 'Off'),
        ),
        onTap: () => showModalBottomSheet<void>(
          context: context,
          useSafeArea: true,
          isScrollControlled: true,
          showDragHandle: true,
          builder: (_) => const _Settings(),
        ),
      ),
    );
  }
}

String _strength(HapticStrength s) => switch (s) {
  HapticStrength.light => _label('خفيف', 'Light'),
  HapticStrength.balanced => _label('متوازن', 'Balanced'),
  HapticStrength.strong => _label('قوي', 'Strong'),
};

class _Settings extends StatefulWidget {
  const _Settings();
  @override
  State<_Settings> createState() => _SettingsState();
}

class _SettingsState extends State<_Settings> {
  String? _status;

  Future<void> _test() async {
    final result = await AppHaptics.testVibration();
    if(mounted && result != null) setState(()=>_status=result);
  }

  String _message(String status) => switch(status){
    'noMotor'=>_label('لم يتعرّف Android على محرّك اهتزاز في هذا الجهاز.','Android did not detect a vibration motor.'),
    'disabled'=>_label('اهتزاز اللمس متوقف في إعدادات الهاتف. فعّله ثم أعد التجربة.','Touch vibration is off in system settings. Enable it and retry.'),
    'failed'=>_label('تعذّر تشغيل النمط التجريبي. جرّب تفعيل اهتزاز اللمس في الهاتف.','The test pattern was unavailable. Check touch vibration in system settings.'),
    'checkSettings'=>_label('قد يكون اهتزاز اللمس متوقفاً. تحقق من شدته في إعدادات الهاتف.','Touch vibration may be off. Check its intensity in system settings.'),
    _=>_label('أُرسل طلب نبضتين. إذا لم تشعر بهما، ارفع شدة اهتزاز اللمس في إعدادات الهاتف.','Two pulses requested. If you felt nothing, increase touch vibration in system settings.'),
  };
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
    valueListenable: AppHaptics.revision,
    builder: (context, _, child) {
      final enabled = AppHaptics.enabled;
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SwitchListTile(
                title: Text(
                  _label('الاهتزازات التفاعلية', 'Touch feedback'),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                value: enabled,
                onChanged: (v) {
                  AppHaptics.configure(enabled: v);
                  AppHaptics.selection();
                },
              ),
              Text(
                _label('مستوى الاهتزاز', 'Intensity'),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                children: [
                  for (final s in HapticStrength.values)
                    ChoiceChip(
                      label: Text(_strength(s)),
                      selected: s == AppHaptics.strength,
                      onSelected: enabled
                          ? (yes) {
                              if (!yes) {
                                AppHaptics.silenceTap();
                                return;
                              }
                              AppHaptics.configure(strength: s);
                              AppHaptics.play(HapticCue.medium, preview: true);
                            }
                          : null,
                    ),
                ],
              ),
              const Divider(),
              for (final g in HapticGroup.values)
                SwitchListTile(
                  value: AppHaptics.active(g),
                  title: Text(switch (g) {
                    HapticGroup.navigation => _label(
                      'التنقل والأزرار',
                      'Navigation and buttons',
                    ),
                    HapticGroup.selection => _label(
                      'الاختيارات والسحب',
                      'Selections and dragging',
                    ),
                    HapticGroup.success => _label(
                      'نجاح العمليات',
                      'Successful actions',
                    ),
                    HapticGroup.alerts => _label(
                      'الأخطاء والتحذيرات',
                      'Errors and warnings',
                    ),
                  }),
                  onChanged: enabled
                      ? (v) {
                          AppHaptics.configure(toggle: g);
                          AppHaptics.selection();
                        }
                      : null,
                ),
              FilledButton.icon(
                onPressed: enabled ? _test : null,
                icon: const Icon(Icons.vibration),
                label: Text(_label('تجربة الاهتزاز', 'Test vibration')),
              ),
              if(enabled && _status!=null)...[
                Semantics(liveRegion:true, child:Text(_message(_status!),textAlign: TextAlign.center)),
                if(_status!='noMotor')TextButton(onPressed:()async{
                  final opened = await AppHaptics.openSoundSettings();
                  if(!opened && mounted) setState(()=>_status='failed');
                },child:Text(_label('إعدادات الصوت والاهتزاز في الهاتف','Phone sound and vibration settings'))),
              ],
              const SizedBox(height: 8),
              Text(
                _label(
                  'تختلف الاستجابة حسب الجهاز وإعدادات النظام. لا يؤثر هذا الخيار على إشعارات الهاتف.',
                  'Feedback depends on your device and system settings. Phone notifications are unaffected.',
                ),
                style: Theme.of(context).textTheme.bodySmall,
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
    },
  );
}
