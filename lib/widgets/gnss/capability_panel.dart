import 'package:flutter/material.dart';

import '../../services/gps/raw_gnss_capability.dart';
import '../../services/gps/raw_gnss_service.dart';
import '../../theme/app_theme.dart';
import '../common/template_parts.dart';
import 'force_full_gnss_card.dart';

/// Panel "Phone capability": jalankan probe dan tampilkan hasilnya.
class CapabilityPanel extends StatefulWidget {
  final Future<RawGnssCheck> Function() onCheck;
  final RawGnssCheck? initial;

  const CapabilityPanel({super.key, required this.onCheck, this.initial});

  @override
  State<CapabilityPanel> createState() => _CapabilityPanelState();
}

class _CapabilityPanelState extends State<CapabilityPanel> {
  RawGnssCheck? _check;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _check = widget.initial;
  }

  Future<void> _run() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final c = await widget.onCheck();
      if (mounted) setState(() => _check = c);
    } on RawGnssException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = _check;
    return TemplateGroupCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Phone capability',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text(
            'Listens to raw GNSS for up to 15 seconds. Stand outdoors with a clear sky.',
            style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
          ),
          const SizedBox(height: 12),
          const ForceFullGnssCard(),
          if (c != null) ...[
            _Verdict(c.eligibility),
            const SizedBox(height: 12),
            _row('Android API', '${c.capabilities.api}'),
            _row(
                'Raw measurements',
                c.capabilities.hasRawMeasurements ||
                        c.capabilities.measurementsSupported
                    ? 'Yes'
                    : 'No'),
            _row(
                'Carrier phase',
                c.capabilities.hasCarrierPhase
                    ? 'Yes (${c.capabilities.adrSats > 0 ? '${c.capabilities.adrSats} sats, ' : ''}'
                        '${(c.capabilities.adrValidRatio * 100).toStringAsFixed(0)}% valid)'
                    : c.eligibility.inconclusive
                        ? '–'
                        : 'No'),
            _row('Dual frequency (L5/E5a)', c.capabilities.hasL5 ? 'Yes' : 'No'),
            _row(
                'Constellations',
                c.capabilities.constellations.isEmpty
                    ? '–'
                    : c.capabilities.constellations.join(', ')),
            _row('Epochs received', '${c.capabilities.epochs}'),
            const SizedBox(height: 8),
          ],
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(_error!,
                  style: const TextStyle(color: AppTheme.errorColor, fontSize: 13)),
            ),
          FilledButton.icon(
            onPressed: _busy ? null : _run,
            icon: _busy
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.fact_check_outlined),
            label: Text(_busy
                ? 'Checking…'
                : c == null
                    ? 'Check this phone'
                    : 'Check again'),
          ),
        ],
      ),
    );
  }

  Widget _row(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(children: [
          Expanded(
              child: Text(k,
                  style: TextStyle(fontSize: 13, color: AppTheme.textSecondary))),
          Flexible(
              child: Text(v,
                  textAlign: TextAlign.right,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600))),
        ]),
      );
}

class _Verdict extends StatelessWidget {
  final RawGnssEligibility e;
  const _Verdict(this.e);

  @override
  Widget build(BuildContext context) {
    final color = e.eligible || e.inconclusive
        ? (e.eligible && e.notes.isEmpty
            ? AppTheme.successColor
            : AppTheme.warningColor)
        : AppTheme.errorColor;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
              e.eligible
                  ? Icons.check_circle
                  : e.inconclusive
                      ? Icons.help_outline
                      : Icons.block,
              color: color,
              size: 20),
          const SizedBox(width: 8),
          Expanded(child: Text(e.message, style: const TextStyle(fontSize: 13))),
        ],
      ),
    );
  }
}
