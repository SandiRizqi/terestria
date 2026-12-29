import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show PlatformViewHitTestBehavior;
import 'package:flutter/services.dart';

import '../../services/ar/ar_platform.dart';

/// Gambar kamera AR beserta objeknya. Kamera berhenti saat app ke latar atau widget ini dilepas.
class ArView extends StatefulWidget {
  const ArView({super.key, required this.onCreated, this.onError, this.useTexture});

  final ValueChanged<ArController> onCreated;
  final ValueChanged<Object>? onError;

  /// Hanya untuk test; default mengikuti platform.
  final bool? useTexture;

  @override
  State<ArView> createState() => _ArViewState();
}

class _ArViewState extends State<ArView> with WidgetsBindingObserver {
  ArController? _controller;
  int? _textureId;
  bool _creating = false;
  bool _paused = false;
  (int, int)? _size;

  bool get _texture => widget.useTexture ?? ArPlatform.usesTexture;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      if (!_paused) unawaited(_controller?.pause());
      _paused = true;
    } else if (state == AppLifecycleState.resumed && _paused) {
      _paused = false;
      unawaited(_controller?.resume());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    // Setelah pemilik layar berhenti mendengarkan `frames`: `cancel` yang tiba sesudah native
    // melepas alirannya menjadi galat, dan Crashlytics mencatatnya sebagai crash.
    final controller = _controller;
    if (controller != null) scheduleMicrotask(() => unawaited(controller.dispose()));
    super.dispose();
  }

  void _attach(int id) {
    final c = ArController(id);
    _controller = c;
    if (_paused) unawaited(c.pause());
    widget.onCreated(c);
  }

  Future<void> _layout(int width, int height) async {
    if (width == 0 || height == 0 || _size == (width, height)) return;
    _size = (width, height);
    final c = _controller;
    if (c != null) return c.resize(width, height);
    if (_creating) return;
    _creating = true;
    try {
      final id = await ArPlatform.createTexture(width, height);
      if (!mounted) return ArController(id).dispose();
      _attach(id);
      setState(() => _textureId = id);
      // Ukuran berubah selama sesi dibuat (mis. HP diputar).
      if (_size != (width, height)) await _controller!.resize(_size!.$1, _size!.$2);
    } catch (e) {
      if (mounted) widget.onError?.call(e);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_texture) {
      return UiKitView(
        viewType: ArPlatform.viewType,
        creationParamsCodec: const StandardMessageCodec(),
        hitTestBehavior: PlatformViewHitTestBehavior.transparent,
        onPlatformViewCreated: _attach,
      );
    }
    final ratio = MediaQuery.devicePixelRatioOf(context);
    return LayoutBuilder(builder: (context, box) {
      final w = (box.maxWidth * ratio).round(), h = (box.maxHeight * ratio).round();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_layout(w, h));
      });
      final id = _textureId;
      return id == null ? const ColoredBox(color: Colors.black) : Texture(textureId: id);
    });
  }
}
