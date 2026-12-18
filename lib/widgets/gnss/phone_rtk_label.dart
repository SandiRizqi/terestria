import 'package:flutter/material.dart';

import '../../services/gps/phone_rtk_controller.dart';

/// Label status Phone RTK di sebelah angka akurasi pada peta: satu-satunya
/// tanda Phone RTK di sana. Penjelasan lengkapnya di Location Provider.
/// [streaming] false berarti posisi di layar berasal dari GPS HP.
({String text, Color color}) phoneRtkLabel(
  PhoneRtkStatus st, {
  required bool streaming,
  String? quality,
}) {
  final waiting = Colors.orange.shade800;
  if (streaming && quality != null) {
    return (
      text: 'Phone RTK ${quality.toUpperCase()}',
      color: switch (quality.toLowerCase()) {
        'fix' => Colors.green,
        'float' => Colors.orange,
        'dgps' || 'autonomous' => Colors.blue,
        _ => Colors.grey,
      },
    );
  }
  return switch (st.state) {
    PhoneRtkState.off when st.needsAccount => (
        text: 'RTK: sign in',
        color: waiting
      ),
    PhoneRtkState.off => (
        text: 'Phone RTK OFF',
        color: Colors.blueGrey.shade600
      ),
    PhoneRtkState.error => (text: 'RTK error', color: Colors.red.shade700),
    PhoneRtkState.starting => (text: 'RTK connecting…', color: waiting),
    PhoneRtkState.running when st.noCorrections => (
        text: 'RTK no data',
        color: waiting
      ),
    PhoneRtkState.running when st.phoneGap != null => (
        text: 'RTK unreliable',
        color: Colors.red.shade700
      ),
    // Pilihan GPS HP bertahan selama RTK tanpa posisi; itu tetap "waiting".
    PhoneRtkState.running
        when st.phoneBetter && (st.last?.hasPosition ?? true) =>
      (
        text: 'Using phone GPS',
        color: Colors.blue
      ),
    PhoneRtkState.running => (text: 'RTK waiting…', color: waiting),
  };
}
