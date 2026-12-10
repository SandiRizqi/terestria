import 'force_full_gnss_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/gps/ntrip_caster.dart';
import '../../services/gps/ntrip_sourcetable.dart';
import '../../services/gps/raw_gnss_service.dart';
import '../../theme/app_theme.dart';
import '../common/template_parts.dart';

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

  const PhoneRtkSettingsCard({
    super.key,
    required this.store,
    required this.onCheck,
    this.initialCheck,
    this.position,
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
  /// layar induk.
  Future<void> save({bool validateAuth = false}) async {
    final profile = _profile();

    // Jika ada user, test auth terlebih dahulu jika validateAuth=true
    if (profile.hasUser && validateAuth) {
      setState(() {
        _error = null;
        _refreshing = true;
      });
      try {
        await widget.store.refreshSourcetable(profile);
        // Auth berhasil, baru simpan
        final pw = _password.text;
        await widget.store.saveProfile(profile, password: pw.isEmpty ? null : pw);
        if (mounted) setState(() => _hasSavedPassword = pw.isNotEmpty);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Kredensial InaCORS berhasil disimpan'),
              backgroundColor: Colors.green,
              duration: const Duration(seconds: 3),
            ),
          );
        }
      } on NtripException catch (e) {
        if (mounted) setState(() => _error = e.message);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Auth gagal: ${e.message}'),
              backgroundColor: Colors.red,
              duration: const Duration(seconds: 5),
            ),
          );
        }
        rethrow;
      } catch (e) {
        if (mounted) setState(() => _error = 'Auth validation failed: $e');
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Auth gagal: $e'),
              backgroundColor: Colors.red,
              duration: const Duration(seconds: 5),
            ),
          );
        }
        rethrow;
      } finally {
        if (mounted) setState(() => _refreshing = false);
      }
    } else {
      // Tanpa user, atau tidak perlu validate
      final pw = _password.text;
      await widget.store.saveProfile(profile, password: pw.isEmpty ? null : pw);
      _password.clear();
      if (pw.isNotEmpty && mounted) setState(() => _hasSavedPassword = true);
      if (mounted && !validateAuth) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Kredensial InaCORS berhasil disimpan'),
            backgroundColor: Colors.green,
            duration: const Duration(seconds: 2),
          ),
        );
      }
    }
  }

  Future<void> _refresh() async {
    final profile = _profile();

    if (!profile.hasUser) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Masukkan User name terlebih dahulu untuk load mountpoints'),
            backgroundColor: Colors.orange,
            duration: const Duration(seconds: 3),
          ),
        );
      }
      return;
    }

    setState(() {
      _refreshing = true;
      _error = null;
    });
    try {
      // Test auth dan load sourcetable
      final t = await widget.store.refreshSourcetable(profile);
      if (mounted) {
        setState(() {
          _table = t.mountpoints;
          _tableAt = t.fetchedAt;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Mountpoints berhasil dimuat (${t.mountpoints.length} stations)'),
            backgroundColor: Colors.green,
            duration: const Duration(seconds: 3),
          ),
        );
      }
    } on NtripException catch (e) {
      if (mounted) setState(() => _error = e.message);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Gagal load mountpoints: ${e.message}'),
            backgroundColor: Colors.red,
            duration: const Duration(seconds: 5),
          ),
        );
      }
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not read mountpoints: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Gagal load mountpoints: $e'),
            backgroundColor: Colors.red,
            duration: const Duration(seconds: 5),
          ),
        );
      }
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
        const SizedBox(height: 12),
        ForceFullGnssCard(
          setForceFullGnss: RawGnssService.instance.setForceFullGnss,
        ),
        _eligibility(),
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
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _refreshing || _checking ? null : () async {
                        try {
                          await save(validateAuth: true);
                        } catch (e) {
                          // Error sudah ditampilkan oleh save()
                        }
                      },
                      icon: const Icon(Icons.save),
                      label: const Text('Save NTRIP Credentials'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _eligibility() {
    final c = _check;
    final ok = c?.eligibility.eligible;
    final color = ok == null
        ? AppTheme.textSecondary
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
                      ? 'Phone not checked yet'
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
    final profile = _profile();
    // Gunakan resolveMountpoint untuk dapat info noEphemeris
    final auto = pos == null
        ? null
        : resolveMountpoint(profile, _table, pos.lat, pos.lon);
    String dist(NtripMountpoint m) => pos == null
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
                      ' · ${auto.distanceKm.toStringAsFixed(0)} km'
                      '${auto.noEphemeris ? ' ⚠️ no ephemeris' : ''}'),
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
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.red[50],
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.red.shade200),
              ),
              child: Row(
                children: [
                  const Icon(Icons.error, color: Colors.red, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _error!,
                      style: TextStyle(fontSize: 12, color: Colors.red.shade800),
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (_locked != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: _testMountpointWarning(rtcm),
          ),
      ],
    );
  }

  Widget _testMountpointWarning(List<NtripMountpoint> rtcm) {
    // Cek apakah mountpoint terpilih tidak mengirim ephemeris
    final selected = rtcm.where((m) => m.name == _locked).firstOrNull;
    // Gunakan hasEphemeris dari NtripMountpoint jika tersedia, fallback ke isRtcm3
    final hasEphemeris = selected != null
        ? (selected.hasEphemeris || selected.isRtcm3)
        : false;

    if (selected != null && !hasEphemeris) {
      return Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: Colors.orange[50],
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Colors.orange.shade200),
        ),
        child: Row(
          children: [
            const Icon(Icons.warning, color: Colors.orange, size: 18),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Mountpoint "${selected.name}" tidak mengirim ephemeris (RTCM 1019). '
                'RTK tidak bisa hitung posisi. Pilih mountpoint lain.',
                style: TextStyle(fontSize: 12, color: Colors.orange.shade800),
              ),
            ),
          ],
        ),
      );
    }

    // Warning jarak jauh - gunakan auto yang sudah dihitung di _mountpoint
    // (didefinisikan sebagai variabel lokal di _mountpoint, bukan di sini)
    // Untuk now, gunakan pilihan manual: cek apakah yang terpilih noEphemeris
    final profile = _profile();
    final autoChoice = widget.position == null
        ? null
        : resolveMountpoint(profile, _table, widget.position!.lat, widget.position!.lon);

    if (autoChoice != null && autoChoice.noEphemeris && _locked == null) {
      return Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: Colors.orange[50],
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Colors.orange.shade200),
        ),
        child: Row(
          children: [
            const Icon(Icons.warning, color: Colors.orange, size: 18),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Mountpoint otomatis "${autoChoice.mountpoint.name}" tidak mengirim ephemeris (RTCM 1019). '
                'RTK tidak bisa hitung posisi. Pilih mountpoint lain.',
                style: TextStyle(fontSize: 12, color: Colors.orange.shade800),
              ),
            ),
          ],
        ),
      );
    }

    if (autoChoice != null && autoChoice.tooFar && autoChoice.mountpoint.name == _locked) {
      return Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: Colors.yellow[50],
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Colors.yellow.shade200),
        ),
        child: Row(
          children: [
            const Icon(Icons.info, color: Colors.yellow, size: 18),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Stasiun terdekat ${autoChoice.distanceKm.toStringAsFixed(0)} km jauhnya. '
                'Expect Float fix lebih sering.',
                style: TextStyle(fontSize: 12, color: Colors.yellow.shade800),
              ),
            ),
          ],
        ),
      );
    }

    return const SizedBox.shrink();
  }
}
