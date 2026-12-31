import 'package:flutter/widgets.dart';
import 'package:flutter_map/flutter_map.dart';

import '../../config/api_config.dart';
import 'reload_on_reconnect.dart';

/// [osmTileLayer] yang dimuat ulang saat sinyal kembali.
Widget onlineOsmLayer() => const ReloadOnReconnect(builder: osmTileLayer);

/// Layer OpenStreetMap langsung dari jaringan. Saat HP offline, tile yang gagal
/// dimuat cukup kosong: `silenceExceptions` mencegah error jaringan tiap tile
/// sampai ke `FlutterError.onError` (dulu tercatat sebagai crash di Crashlytics).
TileLayer osmTileLayer({Key? key}) => TileLayer(
      key: key,
      urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
      userAgentPackageName: ApiConfig.bundleName,
      tileProvider: NetworkTileProvider(silenceExceptions: true),
    );
