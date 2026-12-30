import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import '../compass/compass_sheet.dart';
import 'map_tool_button.dart';

/// Tombol yang ada di setiap peta, supaya ikon, nama, dan warnanya sama di semua layar.
///
/// Urutan di [MapControlsColumn], atas ke bawah: Measure, alat khusus layar, putar ke utara,
/// Compass, Layers, Basemap, Road network, My location (selalu paling bawah).

class LayersMapButton extends StatelessWidget {
  const LayersMapButton({super.key, required this.active, required this.onPressed});

  /// Jumlah layer yang sedang tampil.
  final int active;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => MapToolButton(
        tooltip: 'Layers',
        icon: Icons.layers_outlined,
        active: active > 0,
        onPressed: onPressed,
        badge: active == 0
            ? null
            : Container(
                width: 18,
                height: 18,
                alignment: Alignment.center,
                decoration:
                    const BoxDecoration(color: AppTheme.warningFill, shape: BoxShape.circle),
                child: Text('$active',
                    textScaler: TextScaler.noScaling,
                    style: const TextStyle(
                        color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold)),
              ),
      );
}

class BasemapMapButton extends StatelessWidget {
  const BasemapMapButton({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) =>
      MapToolButton(tooltip: 'Basemap', icon: Icons.map_outlined, onPressed: onPressed);
}

/// Kompas lapangan: azimuth, posisi, dan kualitas GPS.
class CompassMapButton extends StatelessWidget {
  const CompassMapButton({super.key, this.onPressed});

  /// Default: membuka kompas tanpa layar asal.
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => MapToolButton(
        tooltip: 'Compass',
        icon: Icons.navigation_outlined,
        // Tombol peta selalu putih: ikon tetap gelap di mode gelap.
        iconColor: LightPalette.textPrimary,
        onPressed: onPressed ?? () => showCompassSheet(context),
      );
}

class MyLocationMapButton extends StatelessWidget {
  const MyLocationMapButton({super.key, required this.onPressed, this.following = false, this.busy = false});

  /// Peta sedang mengikuti posisi user.
  final bool following;

  /// Sedang menunggu GPS.
  final bool busy;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => MapToolButton(
        tooltip: busy
            ? 'Getting your location'
            : (following ? 'Following your location (tap to stop)' : 'My location'),
        icon: busy
            ? Icons.gps_not_fixed_rounded
            : (following ? Icons.gps_fixed_rounded : Icons.my_location),
        active: following || busy,
        onPressed: onPressed,
      );
}
