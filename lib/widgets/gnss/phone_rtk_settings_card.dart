import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/gps/ntrip_caster.dart';
import '../../services/gps/ntrip_probe.dart';
import '../../services/gps/ntrip_sourcetable.dart';
import '../../services/gps/raw_gnss_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/app_logger.dart';
import '../common/template_parts.dart';
import 'force_full_gnss_card.dart';
import 'phone_rtk_steps.dart';

typedef NtripProbe = Future<NtripProbeResult> Function({
  required String host,
  required int port,
  required String user,
  required String password,
  required String mountpoint,
  required double lat,
  required double lon,
});

/// Pengaturan Phone RTK di layar Location Provider: kelayakan HP, caster
/// NTRIP (InaCORS default), dan mountpoint (otomatis terdekat / kunci manual).
/// Password hanya ke [NtripCasterStore] (Keystore) — tidak pernah ditampilkan
/// ulang maupun dicatat.
class PhoneRtkSettingsCard extends StatefulWidget {
  final NtripCasterStore store;
  final Future<RawGnssCheck> Function() onCheck;
  final RawGnssCheck? initialCheck;

  /// Posisi kasar saat ini untuk jarak mountpoint (boleh null).
  final ({double lat, double lon})? position;

  /// Uji aliran koreksi; default [probeMountpoint].
  final NtripProbe probe;

  const PhoneRtkSettingsCard({
    super.key,
    required this.store,
    required this.onCheck,
    this.initialCheck,
    this.position,
    this.probe = probeMountpoint,
  });

  @override
  State<PhoneRtkSettingsCard> createState() => PhoneRtkSettingsCardState();
}

class PhoneRtkSettingsCardState extends State<PhoneRtkSettingsCard> {
  final _host = TextEditingController();
  final _port = TextEditingController();
  final _user = TextEditingController();
  final _password = TextEditingController();
  bool _hasSavedPassword = false;
  bool _showPassword = false;
  String? _locked;
  List<NtripMountpoint> _table = const [];
  DateTime? _tableAt;
  bool _loading = true;
  bool _refreshing = false;
  bool _checking = false;
  bool _testing = false;
  ({String mountpoint, NtripProbeResult result})? _test;
  String? _error;
  RawGnssCheck? _check;

  RawGnssCheck? get check => _check;

  @override
  void initState() {
    super.initState();
    _check = widget.initialCheck;
    _load();
  }

  Future<void> _load() async {
    final p = await widget.store.loadProfile();
    final pw = await widget.store.password(p).catchError((_) => null);
    final cached = await widget.store.cachedSourcetable();
    if (!mounted) return;
    setState(() {
      _host.text = p.host;
      _port.text = '${p.port}';
      _user.text = p.user;
      _locked = p.lockedMountpoint;
      _hasSavedPassword = pw != null && pw.isNotEmpty;
      if (cached != null && cached.isFor(p)) {
        _table = cached.mountpoints;
        _tableAt = cached.fetchedAt;
      }
      _loading = false;
    });
  }

  NtripCasterProfile _profile() => NtripCasterProfile(
        host: _host.text.trim().isEmpty ? NtripCasterProfile.defaultHost : _host.text.trim(),
        port: int.tryParse(_port.text) ?? NtripCasterProfile.defaultPort,
        user: _user.text.trim(),
        lockedMountpoint: _locked,
      );

  /// Simpan profil (+ password bila diisi). Dipanggil juga oleh tombol Save
  /// layar induk. Tidak butuh internet; pemeriksaan akun ada di [_saveAndTest].
  Future<void> save() async {
    final profile = _profile();
    final pw = _password.text;
    await widget.store.saveProfile(profile, password: pw.isEmpty ? null : pw);
    _password.clear();
    final saved = await widget.store.password(profile);
    if (mounted) {
      setState(() => _hasSavedPassword = saved != null && saved.isNotEmpty);
    }
  }

  /// Simpan lalu minta koreksi sungguhan dari mountpoint. Sourcetable saja
  /// tidak membuktikan akun benar (InaCORS memberikannya tanpa login).
  Future<void> _saveAndTest() async {
    setState(() {
      _testing = true;
      _test = null;
      _error = null;
    });
    try {
      await save();
      final p = _profile();
      final pw = await widget.store.password(p) ?? '';
      if (!p.hasUser || pw.isEmpty) {
        if (mounted) setState(() => _error = 'Enter the user name and password first.');
        return;
      }
      if (_table.isEmpty) await _refresh();
      final pos = widget.position;
      final table = _table.isEmpty && p.isInacors
          ? const [NtripCasterProfile.inacorsNearest]
          : _table;
      // Tanpa posisi: titik tengah Indonesia cukup untuk menguji akun.
      final lat = pos?.lat ?? -2.5, lon = pos?.lon ?? 113.0;
      final mp = resolveMountpoint(p, table, lat, lon)?.mountpoint.name;
      if (mp == null) {
        if (mounted) setState(() => _error ??= 'No RTCM 3 mountpoint on this caster.');
        return;
      }
      final r = await widget.probe(
          host: p.host, port: p.port, user: p.user, password: pw,
          mountpoint: mp, lat: lat, lon: lon);
      logInfo('NTRIP test $mp: ${r.outcome.name}, ${r.bytes} bytes, '
          'RTCM ${r.messages.keys.join(',')}', tag: 'RTK');
      if (mounted) setState(() => _test = (mountpoint: mp, result: r));
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not test the connection: $e');
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  Future<void> _refresh() async {
    setState(() {
      _refreshing = true;
      _error = null;
    });
    try {
      final t = await widget.store.refreshSourcetable(_profile());
      if (mounted) {
        setState(() {
          _table = t.mountpoints;
          _tableAt = t.fetchedAt;
        });
      }
    } on NtripException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not read mountpoints: $e');
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  Future<void> _runCheck() async {
    setState(() {
      _checking = true;
      _error = null;
    });
    try {
      final c = await widget.onCheck();
      if (mounted) setState(() => _check = c);
    } on RawGnssException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  void dispose() {
    _host.dispose();
    _port.dispose();
    _user.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PhoneRtkSteps(
          phoneChecked: _check?.eligibility.eligible == true,
          accountSaved: _hasSavedPassword && _user.text.trim().isNotEmpty,
          connectionOk: _test?.result.ok,
        ),
        const SizedBox(height: 12),
        _eligibility(),
        const SizedBox(height: 12),
        const ForceFullGnssCard(),
        const SizedBox(height: 12),
        TemplateGroupCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('NTRIP caster',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
              const SizedBox(height: 4),
              Text(
                'Default: InaCORS (BIG). Register at nrtk.big.go.id. Your '
                'password is stored encrypted on this phone only.',
                style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
              ),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(
                  flex: 3,
                  child: TextField(
                    key: const Key('ntripHost'),
                    controller: _host,
                    decoration: const InputDecoration(
                        labelText: 'Caster host', border: OutlineInputBorder()),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    key: const Key('ntripPort'),
                    controller: _port,
                    keyboardType: TextInputType.number,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(5),
                    ],
                    decoration: const InputDecoration(
                        labelText: 'Port', border: OutlineInputBorder()),
                  ),
                ),
              ]),
              const SizedBox(height: 12),
              TextField(
                key: const Key('ntripUser'),
                controller: _user,
                autocorrect: false,
                decoration: const InputDecoration(
                    labelText: 'User name', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('ntripPassword'),
                controller: _password,
                obscureText: !_showPassword,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  labelText: 'Password',
                  hintText: _hasSavedPassword ? 'Saved — leave empty to keep' : null,
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    tooltip: _showPassword ? 'Hide' : 'Show',
                    icon: Icon(_showPassword ? Icons.visibility_off : Icons.visibility),
                    onPressed: () => setState(() => _showPassword = !_showPassword),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              _mountpoint(),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!,
                    style: const TextStyle(color: AppTheme.errorColor, fontSize: 12)),
              ],
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _testing || _refreshing ? null : _saveAndTest,
                icon: _testing
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.network_check),
                label: Text(_testing
                    ? 'Testing (up to 25 s)…'
                    : 'Save and test connection'),
              ),
              if (_test != null) _testResult(_test!.mountpoint, _test!.result),
            ],
          ),
        ),
      ],
    );
  }

  Widget _eligibility() {
    final c = _check;
    final retry = c?.eligibility.inconclusive == true;
    final ok = retry ? null : c?.eligibility.eligible;
    final color = ok == null
        ? (retry ? AppTheme.warningText : AppTheme.textSecondary)
        : ok
            ? AppTheme.primaryGreen
            : AppTheme.errorColor;
    return TemplateGroupCard(
      padding: const EdgeInsets.all(12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
              ok == null
                  ? Icons.help_outline
                  : ok
                      ? Icons.check_circle
                      : Icons.block,
              color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  ok == null
                      ? (retry
                          ? 'Not enough satellites to check'
                          : 'Phone not checked yet')
                      : ok
                          ? 'This phone supports Phone RTK'
                          : 'This phone cannot do Phone RTK',
                  style: TextStyle(fontWeight: FontWeight.w700, color: color),
                ),
                const SizedBox(height: 2),
                Text(
                  c?.eligibility.message ??
                      'Checks raw GNSS and carrier phase (about 15 s, outdoors).',
                  style: const TextStyle(fontSize: 12),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: _checking ? null : _runCheck,
            child: Text(_checking ? 'Checking…' : 'Check'),
          ),
        ],
      ),
    );
  }

  Widget _mountpoint() {
    final pos = widget.position;
    final auto = pos == null
        ? null
        : chooseMountpoint(_table, pos.lat, pos.lon);
    String dist(NtripMountpoint m) => pos == null || !m.hasFixedPosition
        ? ''
        : ' · ${distanceKm(pos.lat, pos.lon, m.lat, m.lon).toStringAsFixed(0)} km';
    final rtcm = _table.where((m) => m.isRtcm3).toList();
    if (pos != null) {
      rtcm.sort((a, b) => distanceKm(pos.lat, pos.lon, a.lat, a.lon)
          .compareTo(distanceKm(pos.lat, pos.lon, b.lat, b.lon)));
    }
    final names = rtcm.map((m) => m.name).toSet();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          const Expanded(
            child: Text('Mountpoint',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
          ),
          TextButton.icon(
            onPressed: _refreshing ? null : _refresh,
            icon: _refreshing
                ? const SizedBox(
                    width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.refresh, size: 18),
            label: const Text('Load list'),
          ),
        ]),
        DropdownButtonFormField<String?>(
          key: const Key('ntripMountpoint'),
          isExpanded: true,
          initialValue: _locked,
          decoration: const InputDecoration(border: OutlineInputBorder()),
          items: [
            DropdownMenuItem<String?>(
              value: null,
              child: Text(auto == null
                  ? 'Automatic (nearest)'
                  : 'Automatic — now ${auto.mountpoint.name}'
                      '${auto.isNetwork ? ' (network)' : ''}'
                      '${auto.hasDistance ? ' · ${auto.distanceKm.toStringAsFixed(0)} km' : ''}'),
            ),
            // Kunci manual yang tidak (lagi) ada di daftar tetap ditampilkan.
            if (_locked != null && !names.contains(_locked))
              DropdownMenuItem<String?>(value: _locked, child: Text(_locked!)),
            for (final m in rtcm)
              DropdownMenuItem<String?>(
                value: m.name,
                child: Text('${m.name}${m.isNetwork ? ' (network)' : ''}${dist(m)}',
                    overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (v) => setState(() => _locked = v),
        ),
        const SizedBox(height: 4),
        Text(
          _table.isEmpty
              ? 'Tap "Load list" after entering your account to see mountpoints.'
              : '${rtcm.length} RTCM 3 mountpoints'
                  '${_tableAt == null ? '' : ' · updated ${_tableAt!.toLocal().toString().substring(0, 16)}'}',
          style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
        ),
        if (auto != null && auto.tooFar && _locked == null)
          const Padding(
            padding: EdgeInsets.only(top: 4),
            child: Text(
              'Nearest station is more than 20 km away — expect Float more often.',
              style: TextStyle(fontSize: 12, color: AppTheme.warningColor),
            ),
          ),
      ],
    );
  }

  Widget _testResult(String mountpoint, NtripProbeResult r) {
    final color = !r.ok
        ? AppTheme.errorColor
        : r.hasEphemeris
            ? AppTheme.primaryGreen
            : AppTheme.warningColor;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(r.ok ? Icons.check_circle : Icons.error_outline,
              color: color, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(r.describe(mountpoint),
                style: TextStyle(fontSize: 12, color: color)),
          ),
        ],
      ),
    );
  }
}
