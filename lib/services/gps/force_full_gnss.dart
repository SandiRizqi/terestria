/// Petunjuk mengaktifkan Developer options dan "Force full GNSS measurements"
/// untuk Phone RTK. Tanpa setelan itu banyak HP mematikan GNSS sesaat demi
/// hemat baterai (duty cycling), jadi carrier phase putus-putus dan RTK sulit
/// Fix. Status dibaca dari HP (RawGnssPlugin `developerSettings`); penilaian
/// di sini murni agar teruji tanpa perangkat.
library;

import 'raw_gnss_capability.dart';

class DeveloperGnssStatus {
  /// Developer options sudah dibuka (Build number diketuk 7×).
  final bool developerOptions;

  /// "Force full GNSS measurements" menyala; null = HP tidak mengizinkan app
  /// membacanya.
  final bool? forceFullGnss;

  /// App boleh mengubahnya sendiri (WRITE_SECURE_SETTINGS, hanya lewat adb).
  final bool canWrite;

  const DeveloperGnssStatus(
      {required this.developerOptions,
      required this.forceFullGnss,
      this.canWrite = false});

  factory DeveloperGnssStatus.fromMap(Map<dynamic, dynamic> m) =>
      DeveloperGnssStatus(
        developerOptions: m['developerOptions'] == true,
        forceFullGnss: m['forceFullGnss'] is bool ? m['forceFullGnss'] as bool : null,
        canWrite: m['canWrite'] == true,
      );

  @override
  bool operator ==(Object other) =>
      other is DeveloperGnssStatus &&
      other.developerOptions == developerOptions &&
      other.forceFullGnss == forceFullGnss &&
      other.canWrite == canWrite;

  @override
  int get hashCode => Object.hash(developerOptions, forceFullGnss, canWrite);
}

/// Layar Settings yang dibuka tombol panduan.
enum GuideAction { openAboutPhone, openDeveloperOptions }

class ForceFullGnssGuide {
  final String title;
  final String why;
  final List<String> steps;
  final GuideAction action;

  /// Android 9–11: tanpa setelan ini carrier phase tidak kontinu sama sekali.
  final bool required;

  /// Status setelan tidak bisa dibaca; user diminta memeriksa sendiri.
  final bool unknown;

  /// App bisa menyalakannya langsung (izin diberikan lewat adb).
  final bool canTurnOn;

  const ForceFullGnssGuide({
    required this.title,
    required this.why,
    required this.steps,
    required this.action,
    required this.required,
    required this.unknown,
    this.canTurnOn = false,
  });

  String get actionLabel => action == GuideAction.openAboutPhone
      ? 'Open About phone'
      : 'Open Developer options';
}

const _switchStep =
    'Turn on "Force full GNSS measurements" (in the Debugging or Location '
    'section; use the search icon in Settings if you cannot find it).';
const _returnStep = 'Come back to Terestria and tap "Check again".';

/// Panduan untuk [status] di Android API [api]; null bila semua sudah aktif.
ForceFullGnssGuide? forceFullGnssGuide(DeveloperGnssStatus status,
    {required int api}) {
  final required = api >= dutyCycleFromApi && api < fullTrackingRequestApi;
  final why = required
      ? 'Phone RTK needs this on Android 9–11: without it the phone switches '
          'GNSS off between fixes, so carrier phase keeps breaking and RTK '
          'cannot reach Fix.'
      : 'Optional on this phone: Terestria already asks Android 12+ for '
          'continuous GNSS while Phone RTK runs. Turn this on only if Phone '
          'RTK keeps losing Float. It uses more battery while on.';

  if (!status.developerOptions) {
    return ForceFullGnssGuide(
      title: 'Turn on Developer options and Force full GNSS',
      why: why,
      steps: const [
        'Open Settings > About phone (on some phones: About phone > Software '
            'information).',
        'Tap "Build number" 7 times until you see "You are now a developer". '
            'Enter your screen lock if asked.',
        'Go back to Settings > System > Developer options (or search '
            '"Developer options").',
        _switchStep,
        _returnStep,
      ],
      action: GuideAction.openAboutPhone,
      required: required,
      unknown: false,
      canTurnOn: status.canWrite,
    );
  }
  if (status.forceFullGnss == true) return null;
  final unknown = status.forceFullGnss == null;
  return ForceFullGnssGuide(
    title: unknown
        ? 'Check that Force full GNSS measurements is on'
        : 'Turn on Force full GNSS measurements',
    why: unknown
        ? 'This phone does not let apps read this setting. $why'
        : why,
    steps: const [
      'Open Developer options (button below).',
      _switchStep,
      _returnStep,
    ],
    action: GuideAction.openDeveloperOptions,
    required: required,
    unknown: unknown,
    canTurnOn: status.canWrite,
  );
}
