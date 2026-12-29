import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../services/ar/ar_support.dart';

/// Untuk layar peta yang punya tombol Camera view: [cameraSupported] jadi true bila HP mendukungnya.
mixin CameraViewSupport<T extends StatefulWidget> on State<T> {
  bool cameraSupported = false;

  @override
  void initState() {
    super.initState();
    unawaited(ArSupport.check().then((ok) {
      if (ok && mounted) setState(() => cameraSupported = true);
    }));
  }
}
