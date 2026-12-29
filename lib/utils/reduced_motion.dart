import 'package:flutter/widgets.dart';

/// User meminta animasi dikurangi (Android "Remove animations", iOS "Reduce Motion").
bool reducedMotion(BuildContext context) => MediaQuery.disableAnimationsOf(context);
