import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../models/geo_data_model.dart';
import '../../services/gps/ntrip_sourcetable.dart' show farBaseKm;
import '../../services/gps/phone_rtk_controller.dart';
import '../../services/gps/rtk_solution.dart';
import '../../services/location_service_v2.dart';

/// Satu banner status (warna, ikon, teks).
@immutable
class GpsBanner {
  final Color color;
  final IconData icon;
  final String text;
  const GpsBanner(this.color, this.icon, this.text);

  @override
  bool operator ==(Object other) =>
      other is GpsBanner && other.text == text && other.color == color;

  @override
  int get hashCode => Object.hash(text, color);
}

/// Banner yang perlu tampil — murni agar mudah diuji. Fokus pada kondisi
/// saat titik TIDAK direkam, yang dulu hanya ditandai ikon 8–10 px.
List<GpsBanner> gpsBannersFor({
  required bool usingEmlid,
  required bool isTracking,
  required bool isPaused,
  required GeoPoint? location,
  required EmlidStatus emlid,
  required Duration? sinceEmlidData,
  required Duration sinceScreenOpen,
  int emlidStaleSeconds = 10,
  double weakAccuracyMeters = 20,
}) {
  const red = Color(0xFFC62828);
  const orange = Color(0xFFEF6C00);
  const blue = Color(0xFF1565C0);
  final banners = <GpsBanner>[];

  if (isTracking && isPaused) {
    banners.add(const GpsBanner(
        blue, Icons.pause_circle, 'Tracking paused — points are not recorded'));
  }

  if (usingEmlid) {
    if (emlid.reconnecting) {
      banners.add(GpsBanner(
          orange,
          Icons.sync,
          'RTK receiver disconnected — reconnecting'
          '${emlid.reconnectAttempt > 0 ? ' (attempt ${emlid.reconnectAttempt})' : ''}…'));
    } else if (!emlid.connected) {
      banners.add(const GpsBanner(orange, Icons.link_off,
          'RTK receiver not connected — open Location Provider'));
    } else if (sinceEmlidData != null &&
        sinceEmlidData.inSeconds > emlidStaleSeconds) {
      banners.add(GpsBanner(orange, Icons.hourglass_bottom,
          'No data from the RTK receiver for ${sinceEmlidData.inSeconds} s'));
    } else if (emlid.belowRequirement) {
      banners.add(GpsBanner(
          red,
          Icons.gps_not_fixed,
          'RTK ${(emlid.lastQuality ?? 'unknown').toUpperCase()} — below the '
          'required ${emlid.requiredQuality.toUpperCase()}; points are not '
          'recorded'));
    }
    return banners;
  }

  if (isTracking && !isPaused) {
    if (location == null) {
      if (sinceScreenOpen.inSeconds > 10) {
        banners.add(const GpsBanner(orange, Icons.gps_not_fixed,
            'Waiting for a GPS fix — move to open sky'));
      }
    } else if (!location.recordable &&
        (location.accuracy ?? 0) > weakAccuracyMeters) {
      banners.add(GpsBanner(
          orange,
          Icons.gps_not_fixed,
          'Weak GPS (±${location.accuracy!.toStringAsFixed(0)} m) — points '
          'are held until accuracy improves'));
    }
  }
  return banners;
}

/// Banner Phone RTK (SPEC.md §3.1b): mesin mati/gagal, posisi basi,
/// koreksi NTRIP tidak masuk, base jauh, atau kualitas di bawah syarat.
List<GpsBanner> phoneRtkBannersFor(
  PhoneRtkStatus st, {
  required FixQuality required,
  required DateTime now,
  int staleSeconds = 5,
}) {
  const red = Color(0xFFC62828);
  const orange = Color(0xFFEF6C00);
  const blue = Color(0xFF1565C0);
  switch (st.state) {
    case PhoneRtkState.off when st.needsAccount:
      return const [
        GpsBanner(orange, Icons.login,
            'Phone RTK needs your NTRIP account — using phone GPS. Sign in at '
            'Location Provider.')
      ];
    case PhoneRtkState.off:
      return const [
        GpsBanner(orange, Icons.power_settings_new,
            'Phone RTK is off — using phone GPS.')
      ];
    case PhoneRtkState.error:
      return [
        GpsBanner(orange, Icons.error_outline,
            'Phone RTK stopped: ${st.message ?? 'unknown error'} — using phone GPS')
      ];
    case PhoneRtkState.starting:
      return const [GpsBanner(blue, Icons.sync, 'Starting Phone RTK…')];
    case PhoneRtkState.running:
      break;
  }
  if (st.noCorrections) {
    return [
      GpsBanner(orange, Icons.cloud_off,
          'Phone RTK has no corrections — '
          '${st.message ?? 'check your NTRIP account in Location Provider'}. '
          'Using phone GPS.')
    ];
  }
  if (st.phoneGap case final gap?) {
    return [
      GpsBanner(red, Icons.wrong_location_outlined,
          'Phone RTK is ${gap.toStringAsFixed(0)} m away from the phone\'s own '
          'GPS — satellite signals are probably reflected. Using phone GPS. '
          'Move to open sky.')
    ];
  }
  final last = st.last;
  final age = last == null ? null : now.difference(last.time).inSeconds;
  if (last == null || !last.hasPosition || age! > staleSeconds) {
    final problem = last == null || age! > staleSeconds
        ? null
        : correctionProblem(last,
            mountpoint: st.mountpoint?.mountpoint.name,
            streamingFor: st.streamingFor(now));
    if (problem != null) {
      return [GpsBanner(orange, Icons.cloud_off, '$problem. Using phone GPS.')];
    }
    if (last != null && age! <= staleSeconds) {
      return [
        GpsBanner(
            orange,
            Icons.hourglass_bottom,
            last.hasRtcmEphemeris
                ? 'Phone RTK: waiting for satellites — move to open sky. Using '
                    'phone GPS.'
                : 'Phone RTK: receiving satellite orbit data, this can take '
                    '1–2 minutes. Using phone GPS.')
      ];
    }
    return [
      GpsBanner(
          orange,
          Icons.hourglass_bottom,
          age == null || age > 3600
              ? 'Phone RTK: waiting for satellites — move to open sky'
              : 'No Phone RTK position for $age s — using phone GPS')
    ];
  }
  if (st.phoneBetter) {
    return [
      GpsBanner(blue, Icons.smartphone,
          'The phone\'s own GPS is more accurate right now '
          '(±${last.phone?.accuracy.toStringAsFixed(1) ?? '?'} m, Phone RTK '
          '${last.qualityLabel.toUpperCase()} '
          '±${last.horizontalAccuracy.toStringAsFixed(1)} m). Using phone GPS.')
    ];
  }
  final banners = <GpsBanner>[];
  if (correctionProblem(last, mountpoint: st.mountpoint?.mountpoint.name)
      case final problem?) {
    banners.add(GpsBanner(orange, Icons.cloud_off, problem));
  }
  final q = last.qualityLabel;
  final acc = last.horizontalAccuracy;
  if (required == FixQuality.corrected &&
      meetsFixRequirement(required, q) &&
      !meetsFixRequirement(required, q, accuracy: acc)) {
    banners.add(GpsBanner(
        orange,
        Icons.gps_not_fixed,
        'Phone RTK ${q.toUpperCase()} ±${acc.toStringAsFixed(1)} m — Corrected '
        'needs ${correctedMaxAccuracyMeters.toStringAsFixed(0)} m or better, '
        'which phones only reach with FIX; points are not recorded. To record '
        'them, set Required Fix Quality to Any.'));
  } else if (!meetsFixRequirement(required, q)) {
    banners.add(GpsBanner(
        red,
        Icons.gps_not_fixed,
        'Phone RTK ${q.toUpperCase()} — below the required '
        '${required.name.toUpperCase()}; points are not recorded'
        '${q == 'float' || q == 'dgps' ? '. To use it, set Required Fix Quality to Any.' : ''}'));
  }
  final mp = st.mountpoint;
  // Jarak nyata dari posisi base yang dikirim caster; sourcetable hanya
  // cadangan (mountpoint "nearest" tidak punya koordinat bermakna).
  final km = last.baselineKm > 0
      ? last.baselineKm
      : mp != null && mp.tooFar
          ? mp.distanceKm
          : 0.0;
  if (km > farBaseKm) {
    banners.add(GpsBanner(orange, Icons.social_distance,
        'Base station is ${km.toStringAsFixed(0)} km away — expect Float and '
        'lower accuracy'));
  }
  return banners;
}

/// Banner status GPS di layar pengambilan data. Memperbarui diri tiap detik
/// (umur data RTK) tanpa me-rebuild layar peta.
class GpsStatusBanners extends StatefulWidget {
  final ValueListenable<GeoPoint?> location;
  final ValueListenable<EmlidStatus> emlidStatus;
  final bool usingEmlid;
  final bool isTracking;
  final bool isPaused;
  final DateTime? Function() lastEmlidDataTime;
  final int emlidStaleSeconds;

  const GpsStatusBanners({
    super.key,
    required this.location,
    required this.emlidStatus,
    required this.usingEmlid,
    required this.isTracking,
    required this.isPaused,
    required this.lastEmlidDataTime,
    this.emlidStaleSeconds = 10,
  });

  @override
  State<GpsStatusBanners> createState() => _GpsStatusBannersState();
}

class _GpsStatusBannersState extends State<GpsStatusBanners> {
  final DateTime _openedAt = DateTime.now();
  Timer? _ticker;
  List<GpsBanner> _banners = const [];

  @override
  void initState() {
    super.initState();
    widget.location.addListener(_recompute);
    widget.emlidStatus.addListener(_recompute);
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _recompute());
    _banners = _compute();
  }

  @override
  void didUpdateWidget(GpsStatusBanners oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.location != widget.location) {
      oldWidget.location.removeListener(_recompute);
      widget.location.addListener(_recompute);
    }
    if (oldWidget.emlidStatus != widget.emlidStatus) {
      oldWidget.emlidStatus.removeListener(_recompute);
      widget.emlidStatus.addListener(_recompute);
    }
    _banners = _compute();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    widget.location.removeListener(_recompute);
    widget.emlidStatus.removeListener(_recompute);
    super.dispose();
  }

  List<GpsBanner> _compute() {
    final now = DateTime.now();
    final last = widget.lastEmlidDataTime();
    return gpsBannersFor(
      usingEmlid: widget.usingEmlid,
      isTracking: widget.isTracking,
      isPaused: widget.isPaused,
      location: widget.location.value,
      emlid: widget.emlidStatus.value,
      sinceEmlidData: last == null ? null : now.difference(last),
      sinceScreenOpen: now.difference(_openedAt),
      emlidStaleSeconds: widget.emlidStaleSeconds,
    );
  }

  void _recompute() {
    if (!mounted) return;
    final next = _compute();
    if (listEquals(next, _banners)) return; // hindari rebuild tiap detik
    setState(() => _banners = next);
  }

  @override
  Widget build(BuildContext context) => _BannerList(_banners);
}

/// Penjelasan status Phone RTK, untuk layar Location Provider (di peta hanya
/// label singkat, lihat `phoneRtkLabel`).
class PhoneRtkBanners extends StatelessWidget {
  final ValueListenable<PhoneRtkStatus> status;
  final FixQuality requiredQuality;
  const PhoneRtkBanners(
      {super.key, required this.status, required this.requiredQuality});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: status,
        builder: (_, st, __) => _BannerList(phoneRtkBannersFor(st,
            required: requiredQuality, now: DateTime.now())),
      );
}

class _BannerList extends StatelessWidget {
  final List<GpsBanner> banners;
  const _BannerList(this.banners);

  @override
  Widget build(BuildContext context) {
    if (banners.isEmpty) return const SizedBox.shrink();
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final b in banners)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(top: 6),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: b.color,
              borderRadius: BorderRadius.circular(12),
              boxShadow: const [
                BoxShadow(
                    color: Color(0x33000000), blurRadius: 6, offset: Offset(0, 2)),
              ],
            ),
            child: Row(
              children: [
                Icon(b.icon, color: Colors.white, size: 22),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    b.text,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
