import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../theme/app_theme.dart';

/// Pernyataan wajib Google untuk app yang memakai ARCore
/// (developers.google.com/ar/develop/privacy-requirements).
class ArCoreNotice extends StatelessWidget {
  const ArCoreNotice({super.key, this.openUrl = _openInBrowser});

  static final playServices = Uri.parse('https://play.google.com/store/apps/details?id=com.google.ar.core');
  static final privacy = Uri.parse('https://policies.google.com/privacy');

  /// Pembuka URL; test menggantinya supaya tidak membuka browser.
  final Future<bool> Function(Uri uri) openUrl;

  static Future<bool> _openInBrowser(Uri uri) => launchUrl(uri, mode: LaunchMode.externalApplication);

  Future<void> _open(BuildContext context, Uri uri) async {
    final messenger = ScaffoldMessenger.of(context);
    var opened = false;
    try {
      opened = await openUrl(uri);
    } catch (_) {}
    if (!opened) messenger.showSnackBar(const SnackBar(content: Text('Could not open the page.')));
  }

  @override
  Widget build(BuildContext context) {
    Widget link(String title, Uri uri) => ListTile(
          title: Text(title),
          trailing: Icon(Icons.open_in_new_rounded, size: 20, color: AppTheme.textSecondary),
          onTap: () => _open(context, uri),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
        child: Text(
          'This application runs on Google Play Services for AR (ARCore), which is provided by Google and '
          'governed by the Google Privacy Policy.',
          style: TextStyle(fontSize: 14, height: 1.4, color: AppTheme.textPrimary),
        ),
      ),
      link('Google Play Services for AR', playServices),
      link('Google Privacy Policy', privacy),
    ]);
  }
}
