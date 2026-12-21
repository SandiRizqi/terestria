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
import 'ntrip_account_card.dart';
import 'phone_rtk_guard.dart';
import 'phone_rtk_steps.dart';
import '../../utils/ui_feedback.dart';
import '../common/modal_parts.dart';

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

  /// Akun berganti atau keluar ([signedIn] false): mesin yang sedang jalan
  /// masih memakai akun lama.
  final Future<void> Function(bool signedIn)? onAccountChanged;

  /// Uji, ganti, dan keluar akun menghentikan mesin yang sedang jalan; false =
  /// user membatalkan.
  final Future<bool> Function(BuildContext) mayInterrupt;

  const PhoneRtkSettingsCard({
    super.key,
    required this.store,
    required this.onCheck,
    this.initialCheck,
    this.position,
    this.probe = probeMountpoint,
    this.onAccountChanged,
    this.mayInterrupt = mayInterruptPhoneRtk,
  });

  @override
  State<PhoneRtkSettingsCard> createState() => PhoneRtkSettingsCardState();
}

class PhoneRtkSettingsCardState extends State<PhoneRtkSettingsCard> {
  final _host = TextEditingController();
  final _port = TextEditingController();
  final _user = TextEditingController();
  final _password = TextEditingController();
  NtripCasterProfile _saved = const NtripCasterProfile();
  NtripAccount _account = const NtripAccount(NtripAccountState.none);

  /// Form terbuka untuk ganti akun; akun lama tetap dipakai sampai yang baru
  /// diterima.
  bool _switchingAccount = false;

  /// Hasil uji terakhir tidak membuktikan akunnya salah (mis. tanpa internet).
  NtripProbeOutcome? _unproven;
  bool _showPassword = false;
  String? _locked;
  List<NtripMountpoint> _table = const [];
  DateTime? _tableAt;
  String? _tableHost;

  static String _hostOf(NtripCasterProfile p) => '${p.host}:${p.port}';
  bool _loading = true;
  bool _refreshing = false;
  bool _checking = false;
  bool _testing = false;
  ({String mountpoint, NtripProbeResult result})? _test;
  String? _error;
  RawGnssCheck? _check;

  RawGnssCheck? get check => _check;

  bool get _signedIn => _account.state != NtripAccountState.none;
  bool get _showForm => !_signedIn || _switchingAccount;

  /// Password sudah diketik tetapi belum Sign in.
  bool get hasPendingAccount => _showForm && _password.text.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _check = widget.initialCheck;
    _load();
  }

  Future<void> _load() async {
    final p = await widget.store.loadProfile();
    final pw = await widget.store.password(p).catchError((_) => null);
    final hasAccount = p.hasUser && pw != null && pw.isNotEmpty;
    final account = hasAccount
        ? await widget.store.account()
        : const NtripAccount(NtripAccountState.none);
    final cached = await widget.store.cachedSourcetable();
    if (!mounted) return;
    setState(() {
      _host.text = p.host;
      _port.text = '${p.port}';
      _user.text = p.user;
      _locked = p.lockedMountpoint;
      _saved = p;
      _account = account;
      if (cached != null && cached.isFor(p)) {
        _table = cached.mountpoints;
        _tableHost = _hostOf(p);
        _tableAt = cached.fetchedAt;
      }
      _loading = false;
    });
  }

  NtripCasterProfile _profile() => _showForm
      ? NtripCasterProfile(
          host: _host.text.trim().isEmpty
              ? NtripCasterProfile.defaultHost
              : _host.text.trim(),
          port: int.tryParse(_port.text) ?? NtripCasterProfile.defaultPort,
          user: _user.text.trim(),
          lockedMountpoint: _locked,
        )
      : _saved.copyWith(lockedMountpoint: _locked, clearLock: _locked == null);

  /// Simpan mountpoint (dan caster bila belum ada akun). Dipanggil tombol Save
  /// layar induk; tidak butuh internet. Akun hanya disimpan lewat Sign in.
  Future<void> save() async {
    final base = _signedIn ? _saved : _profile().copyWith(user: '');
    final profile =
        base.copyWith(lockedMountpoint: _locked, clearLock: _locked == null);
    await widget.store.saveProfile(profile);
    if (mounted) setState(() => _saved = profile);
  }

  /// Minta koreksi sungguhan dari mountpoint. Sourcetable saja tidak
  /// membuktikan akun benar (InaCORS memberikannya tanpa login). null = gagal
  /// sebelum sempat diuji ([_error] berisi sebabnya).
  Future<NtripProbeOutcome?> _probe(NtripCasterProfile p, String pw) async {
    // Daftar milik caster lain tidak berlaku untuk akun ini.
    if (_table.isEmpty || _tableHost != _hostOf(p)) {
      _table = const [];
      if (await _refresh() == 'unauthorized') {
        return NtripProbeOutcome.unauthorized;
      }
    }
    final pos = widget.position;
    final table = _table.isEmpty && p.isInacors
        ? const [NtripCasterProfile.inacorsNearest]
        : _table;
    // Tanpa posisi: titik tengah Indonesia cukup untuk menguji akun.
    final lat = pos?.lat ?? -2.5, lon = pos?.lon ?? 113.0;
    final mp = resolveMountpoint(p, table, lat, lon)?.mountpoint.name;
    if (mp == null) {
      if (mounted) {
        setState(() => _error ??= 'No RTCM 3 mountpoint on this caster.');
      }
      return null;
    }
    final r = await widget.probe(
        host: p.host, port: p.port, user: p.user, password: pw,
        mountpoint: mp, lat: lat, lon: lon);
    logInfo('NTRIP test $mp: ${r.outcome.name}, ${r.bytes} bytes, '
        'RTCM ${r.messages.keys.join(',')}', tag: 'RTK');
    if (mounted) setState(() => _test = (mountpoint: mp, result: r));
    return r.outcome;
  }

  Future<void> _whileTesting(Future<void> Function() action) async {
    setState(() {
      _testing = true;
      _test = null;
      _error = null;
      _unproven = null;
    });
    try {
      await action();
    } catch (e, st) {
      final msg = loggedErrorMessage('Could not check the account', e, stack: st, tag: 'RTK');
      if (mounted) setState(() => _error = msg);
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  Future<void> _signIn() => _whileTesting(() async {
        final p = _profile();
        final pw = _password.text;
        if (!p.hasUser || pw.isEmpty) {
          setState(() => _error = 'Enter the user name and password first.');
          return;
        }
        if (!await widget.mayInterrupt(context) || !mounted) return;
        final outcome = await _probe(p, pw) ?? NtripProbeOutcome.unexpected;
        if (await _store(p, pw, outcome)) return;
        if (mounted && outcome != NtripProbeOutcome.unauthorized) {
          setState(() => _unproven = outcome);
        }
      });

  /// Simpan akun yang belum bisa dibuktikan, mis. di lokasi tanpa internet.
  Future<void> _saveUnverified() async {
    final outcome = _unproven;
    if (outcome == null) return;
    await _whileTesting(() async {
      final p = _profile();
      final pw = _password.text;
      if (!p.hasUser || pw.isEmpty) {
        setState(() => _error = 'Enter the user name and password first.');
        return;
      }
      if (!await widget.mayInterrupt(context) || !mounted) return;
      await _store(p, pw, outcome, evenUnverified: true);
    });
  }

  Future<bool> _store(
      NtripCasterProfile p, String pw, NtripProbeOutcome outcome,
      {bool evenUnverified = false}) async {
    if (!await widget.store
        .signIn(p, pw, outcome, evenUnverified: evenUnverified)) {
      return false;
    }
    final account = await widget.store.account();
    _password.clear();
    if (mounted) {
      setState(() {
        _saved = p;
        _account = account;
        _switchingAccount = false;
        _showPassword = false;
        _error = null; // mis. daftar mountpoint gagal, akunnya diterima
      });
    }
    await widget.onAccountChanged?.call(true);
    return true;
  }

  Future<void> _checkAgain() => _whileTesting(() async {
        if (!await widget.mayInterrupt(context) || !mounted) return;
        final p = _profile();
        final outcome = await _probe(p, await widget.store.password(p) ?? '');
        final state = switch (outcome) {
          NtripProbeOutcome.ok ||
          NtripProbeOutcome.noData =>
            NtripAccountState.verified,
          NtripProbeOutcome.unauthorized => NtripAccountState.rejected,
          _ => null, // tidak membuktikan apa pun
        };
        if (state == null) return;
        await widget.store.markAccount(p, state);
        final account = await widget.store.account();
        if (mounted) {
          setState(() {
            _account = account;
            if (state == NtripAccountState.verified) _error = null;
          });
        }
      });

  void _startSwitch() => setState(() {
        _switchingAccount = true;
        _user.clear();
        _password.clear();
        _test = null;
        _error = null;
      });

  void _cancelSwitch() => setState(() {
        _switchingAccount = false;
        _host.text = _saved.host;
        _port.text = '${_saved.port}';
        _user.text = _saved.user;
        _password.clear();
        _test = null;
        _error = null;
        _unproven = null;
      });

  Future<void> _signOut() async {
    if (!await widget.mayInterrupt(context) || !mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AppAlertDialog(
        title: const Text('Sign out of the NTRIP account?'),
        content: Text('The password of "${_saved.user}" is removed from this '
            'phone. Phone RTK stops until you sign in again.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Sign out')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await widget.store.signOut();
    } catch (e, st) {
      final msg = loggedErrorMessage('Could not sign out', e, stack: st, tag: 'RTK');
      if (mounted) setState(() => _error = msg);
      return;
    }
    if (mounted) {
      setState(() {
        _saved = NtripCasterProfile(host: _saved.host, port: _saved.port);
        _account = const NtripAccount(NtripAccountState.none);
        _locked = null;
        _user.clear();
        _password.clear();
        _test = null;
        _error = null;
      });
    }
    await widget.onAccountChanged?.call(false);
  }

  /// Kode [NtripException] bila gagal; null = berhasil atau gagal lain.
  Future<String?> _refresh() async {
    setState(() {
      _refreshing = true;
      _error = null;
    });
    try {
      final p = _profile();
      final typed = _showForm ? _password.text : '';
      final t = await widget.store.refreshSourcetable(p,
          typedPassword: typed.isEmpty ? null : typed);
      if (mounted) {
        setState(() {
          _table = t.mountpoints;
          _tableHost = _hostOf(p);
          _tableAt = t.fetchedAt;
        });
      }
    } on NtripException catch (e) {
      if (mounted) setState(() => _error = e.message);
      return e.code;
    } catch (e, st) {
      final msg = loggedErrorMessage('Could not read mountpoints', e, stack: st, tag: 'RTK');
      if (mounted) setState(() => _error = msg);
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
    return null;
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
          signedIn: _account.state == NtripAccountState.verified,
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
              if (_showForm)
                _form()
              else
                NtripAccountCard(
                  profile: _saved,
                  account: _account,
                  busy: _testing,
                  onCheck: _checkAgain,
                  onSwitch: _startSwitch,
                  onSignOut: _signOut,
                ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!,
                    style: TextStyle(color: AppTheme.errorText, fontSize: 12)),
              ],
              if (_test != null) _testResult(_test!.mountpoint, _test!.result),
              if (_unproven != null && _showForm) ...[
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: _testing ? null : _saveUnverified,
                  child: const Text('Save without checking'),
                ),
              ],
              const SizedBox(height: 16),
              _mountpoint(),
            ],
          ),
        ),
      ],
    );
  }

  Widget _form() => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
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
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(
                tooltip: _showPassword ? 'Hide' : 'Show',
                icon: Icon(_showPassword ? Icons.visibility_off : Icons.visibility),
                onPressed: () => setState(() => _showPassword = !_showPassword),
              ),
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _testing || _refreshing ? null : _signIn,
            icon: _testing
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.login),
            label: Text(_testing ? 'Checking (up to 25 s)…' : 'Sign in'),
          ),
          if (_switchingAccount)
            TextButton(
              onPressed: _testing ? null : _cancelSwitch,
              child: Text('Keep using ${_saved.user}',
                  overflow: TextOverflow.ellipsis),
            ),
        ],
      );

  Widget _eligibility() {
    final c = _check;
    final retry = c?.eligibility.inconclusive == true;
    final ok = retry ? null : c?.eligibility.eligible;
    final color = ok == null
        ? (retry ? AppTheme.warningText : AppTheme.textSecondary)
        : ok
            ? AppTheme.primaryGreen
            : AppTheme.errorText;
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
                  : 'Automatic, now ${auto.mountpoint.name}'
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
          Padding(
            padding: EdgeInsets.only(top: 4),
            child: Text(
              'Nearest station is more than 20 km away. Expect Float more often.',
              style: TextStyle(fontSize: 12, color: AppTheme.warningText),
            ),
          ),
      ],
    );
  }

  Widget _testResult(String mountpoint, NtripProbeResult r) {
    final color = !r.ok
        ? AppTheme.errorText
        : r.hasEphemeris
            ? AppTheme.primaryGreen
            : AppTheme.warningText;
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
