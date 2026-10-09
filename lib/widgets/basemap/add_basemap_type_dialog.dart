import 'package:flutter/material.dart';
import '../../models/basemap_model.dart';
import '../../theme/app_theme.dart';
import '../common/template_parts.dart';
import 'tms_basemap_dialog.dart';

/// Pilihan dari layar "Add Basemap".
sealed class AddBasemapChoice {
  const AddBasemapChoice();
}

/// Basemap TMS yang sudah diisi (simpan langsung).
class AddTmsBasemap extends AddBasemapChoice {
  final Basemap basemap;
  const AddTmsBasemap(this.basemap);
}

/// Lanjut ke daftar basemap cloud (alur lama).
class AddCloudBasemap extends AddBasemapChoice {
  const AddCloudBasemap();
}

/// Lanjut memilih file GeoPDF (alur lama).
class AddPdfBasemap extends AddBasemapChoice {
  const AddPdfBasemap();
}

enum _Source { cloud, tms, pdf }

/// Layar penuh "Add Basemap" (template): sumber From Cloud | TMS URL |
/// GeoPDF di atas. TMS = isian + Save; Cloud / GeoPDF = penjelasan + tombol
/// yang meneruskan ke alur lama. Tutup = tidak ada pilihan (null).
class AddBasemapTypeDialog extends StatefulWidget {
  const AddBasemapTypeDialog({super.key});

  @override
  State<AddBasemapTypeDialog> createState() => _AddBasemapTypeDialogState();
}

class _AddBasemapTypeDialogState extends State<AddBasemapTypeDialog> {
  final _form = GlobalKey<TmsBasemapFormState>();
  _Source _source = _Source.tms;

  void _submit() {
    switch (_source) {
      case _Source.tms:
        final basemap = _form.currentState!.submit();
        if (basemap != null) Navigator.pop(context, AddTmsBasemap(basemap));
      case _Source.cloud:
        Navigator.pop(context, const AddCloudBasemap());
      case _Source.pdf:
        Navigator.pop(context, const AddPdfBasemap());
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog.fullscreen(
      backgroundColor: AppTheme.scaffoldBackground,
      child: Scaffold(
        backgroundColor: AppTheme.scaffoldBackground,
        appBar: templateAppBar(context, title: 'Add Basemap', close: true),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            Row(
              children: [
                _sourceCard(_Source.cloud, Icons.cloud_outlined, 'From Cloud'),
                const SizedBox(width: 10),
                _sourceCard(_Source.tms, Icons.link_rounded, 'TMS URL'),
                const SizedBox(width: 10),
                _sourceCard(
                    _Source.pdf, Icons.description_outlined, 'GeoPDF'),
              ],
            ),
            const SizedBox(height: 20),
            // Isian TMS tetap hidup saat sumber lain dilihat (ketikan tidak
            // hilang bila tak sengaja berganti sumber).
            Visibility(
              visible: _source == _Source.tms,
              maintainState: true,
              child: TmsBasemapForm(key: _form),
            ),
            if (_source == _Source.cloud)
              _explain(
                  Icons.cloud_download_outlined,
                  'Add basemap from cloud repository',
                  'You need to be online. Pick one or more basemaps shared '
                      'on the server.'),
            if (_source == _Source.pdf)
              _explain(
                  Icons.picture_as_pdf_outlined,
                  'Upload georeferenced PDF map',
                  'Choose a GeoPDF file on this phone. It is processed in the '
                      'background; progress shows in the basemap list.'),
          ],
        ),
        bottomNavigationBar: BasemapPrimaryBar(
          label: switch (_source) {
            _Source.tms => 'Save',
            _Source.cloud => 'Browse cloud basemaps',
            _Source.pdf => 'Choose PDF file',
          },
          onPressed: _submit,
        ),
      ),
    );
  }

  Widget _sourceCard(_Source source, IconData icon, String label) {
    final selected = _source == source;
    final radius = BorderRadius.circular(18);
    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        child: Material(
          color: selected
              ? AppTheme.primaryGreen.withValues(alpha: 0.10)
              : AppTheme.cardBackground,
          borderRadius: radius,
          child: InkWell(
            onTap: () => setState(() => _source = source),
            borderRadius: radius,
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 6),
              foregroundDecoration: BoxDecoration(
                borderRadius: radius,
                border: selected
                    ? Border.all(color: AppTheme.primaryGreen, width: 2)
                    : Border.all(color: Colors.grey.shade200),
              ),
              child: Column(
                children: [
                  Icon(icon,
                      size: 26,
                      color: selected
                          ? AppTheme.primaryGreen
                          : AppTheme.textSecondary),
                  const SizedBox(height: 8),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      label,
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                        color: selected
                            ? AppTheme.primaryGreen
                            : AppTheme.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _explain(IconData icon, String title, String body) {
    return TemplateCard(
      padding: const EdgeInsets.all(18),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconTile(icon: icon, color: AppTheme.primaryGreen, size: 48),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: const TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.textPrimary)),
                const SizedBox(height: 4),
                Text(body,
                    style: const TextStyle(
                        fontSize: 13, color: AppTheme.textSecondary)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
