import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/services.dart';

import 'ar_frame.dart';
import 'ar_mesh.dart';

enum ArAvailability {
  supported,

  /// Android: HP mendukung, Google Play Services for AR belum terpasang atau perlu diperbarui.
  needsInstall,
  unsupported,

  /// Belum bisa dipastikan (mis. tanpa jaringan).
  unknown,
}

/// Jembatan ke ARCore dan ARKit (tasks/spec-ar-view.md (LociMap) §5). Kontrak sama di `ArViewPlugin.kt` dan
/// `ArViewPlugin.swift`; native tidak mengenal rute, record, atau koordinat bumi.
class ArPlatform {
  const ArPlatform._();

  static const channelName = 'io.github.sandirizqi.terestria/ar';
  static const viewType = 'io.github.sandirizqi.terestria/ar_view';
  static const _channel = MethodChannel(channelName);

  static Future<ArAvailability> availability() async {
    try {
      final name = await _channel.invokeMethod<String>('availability');
      return ArAvailability.values.asNameMap()[name] ?? ArAvailability.unknown;
    } on MissingPluginException {
      return ArAvailability.unsupported;
    } on PlatformException {
      return ArAvailability.unknown;
    }
  }

  /// Android: minta pemasangan Google Play Services for AR. True bila sudah siap; false bila layar
  /// pemasangan dibuka (panggil lagi setelah app kembali ke depan). Ditolak user: [PlatformException].
  static Future<bool> requestInstall() async => await _channel.invokeMethod<bool>('requestInstall') ?? false;

  /// Android menggambar ke Texture Flutter; iPhone memakai platform view.
  static bool get usesTexture => Platform.isAndroid;

  static Future<int> createTexture(int width, int height) async =>
      (await _channel.invokeMethod<int>('create', {'width': width, 'height': height}))!;
}

/// Satu sesi AR yang sedang tampil.
class ArController {
  ArController(int id)
      : _channel = MethodChannel('${ArPlatform.viewType}_$id'),
        _events = EventChannel('${ArPlatform.viewType}_$id/frames');

  final MethodChannel _channel;
  final EventChannel _events;

  /// Pembaruan kamera, paling banyak sekali per frame kamera. Sesi yang gagal dibuka (mis. izin kamera
  /// ditolak) muncul sebagai [PlatformException] di aliran ini.
  late final Stream<ArFrame> frames = _events
      .receiveBroadcastStream()
      .map((e) => ArFrame.fromMap(e as Map<Object?, Object?>))
      .where((f) => f != null)
      .cast<ArFrame>();

  /// Ganti semua objek yang digambar.
  Future<void> setMeshes(List<ArMesh> meshes) =>
      _channel.invokeMethod('setMeshes', {'meshes': [for (final m in meshes) m.toMap()]});

  /// Letak objek di ruang AR. [yaw] radian mengelilingi sumbu y (berlawanan jarum jam dari atas).
  Future<void> setTransform({required double yaw, required double x, required double y, required double z}) =>
      _channel.invokeMethod('setTransform', {'yaw': yaw, 'x': x, 'y': y, 'z': z});

  Future<void> resize(int width, int height) => _channel.invokeMethod('resize', {'width': width, 'height': height});
  Future<void> pause() => _channel.invokeMethod('pause');
  Future<void> resume() => _channel.invokeMethod('resume');
  Future<void> dispose() => _channel.invokeMethod('dispose');
}
