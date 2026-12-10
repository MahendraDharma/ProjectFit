// Profile › Your data › Personal server — the owner-only, opt-in Personal
// Server Mode (lib/sync/personal_server.dart). Off by default; switching it on
// needs a tailnet https address and a token first. Shows what the server holds
// (uploaded / removed here / deletions waiting) and the last error CODE.

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../l10n/app_localizations.dart';
import '../../state/clock_format.dart' show formatClockOf;
import '../../sync/personal_server.dart';
import '../../sync/server_compute.dart';
import '../ui2.dart';
import 'profile.dart';

class PersonalServerScreen extends StatefulWidget {
  const PersonalServerScreen({super.key, this.sync});

  /// Test seam; the app-wide instance otherwise.
  final PersonalServerSync? sync;

  @override
  State<PersonalServerScreen> createState() => _PersonalServerScreenState();
}

class _PersonalServerScreenState extends State<PersonalServerScreen> {
  PersonalServerSync get _sync => widget.sync ?? PersonalServerSync.instance;

  final _url = TextEditingController();
  final _token = TextEditingController();
  PersonalServerStatus? _status;
  bool _busy = false;

  /// Hybrid server compute (sync/server_compute.dart); null until read.
  bool? _compute;
  String? _note;
  bool _noteFailed = false;

  /// The address's problem, written under the field rather than in the
  /// result card at the top.
  String? _urlError;

  @override
  void initState() {
    super.initState();
    _reload(seedFields: true);
  }

  @override
  void dispose() {
    _url.dispose();
    _token.dispose();
    super.dispose();
  }

  Future<void> _reload({bool seedFields = false}) async {
    final s = await _sync.status();
    final compute = await ServerCompute.isEnabled();
    if (!mounted) return;
    setState(() {
      _status = s;
      _compute = compute;
      if (seedFields) _url.text = s.config.baseUrl;
    });
  }

  Future<void> _run(Future<(String, bool)> Function() job) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _note = null;
    });
    try {
      final (text, failed) = await job();
      if (mounted) {
        setState(() {
          _note = text;
          _noteFailed = failed;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
      await _reload();
    }
  }

  String? _urlProblem(AppLocalizations? l, String url) =>
      switch (validatePersonalServerUrl(url)) {
        null => null,
        PersonalServerUrlProblem.empty =>
          l?.pserverUrlEmpty ?? 'Type the server address',
        PersonalServerUrlProblem.notHttps =>
          l?.pserverUrlNotHttps ?? 'The address must start with https://',
        PersonalServerUrlProblem.notTailnet =>
          l?.pserverUrlNotTailnet ?? 'Use your tailnet name, ending in .ts.net',
        PersonalServerUrlProblem.extraParts =>
          l?.pserverUrlExtraParts ?? 'No ?, # or user name in the address',
      };

  String _err(AppLocalizations? l, String code) =>
      l?.pserverError(code) ?? 'Failed: $code';

  Future<(String, bool)> _save(AppLocalizations? l) async {
    final problem = _urlProblem(l, _url.text);
    if (mounted) setState(() => _urlError = problem);
    // Said under the field; an empty note draws no result card.
    if (problem != null) return ('', true);
    final typed = _token.text.trim();
    await _sync.settings.save(
      baseUrl: _url.text.trim(),
      token: typed.isEmpty ? null : typed,
    );
    _token.clear();
    return (l?.pserverSaved ?? 'Saved', false);
  }

  Future<(String, bool)> _test(AppLocalizations? l) async {
    final cfg = await _sync.settings.load();
    final code = await _sync.testConnection(cfg);
    if (code == null) {
      return (
        l?.pserverTestOk ?? 'The server answered and accepted the token',
        false,
      );
    }
    return (_err(l, code), true);
  }

  Future<(String, bool)> _toggle(AppLocalizations? l, bool on) async {
    if (on) {
      final cfg = await _sync.settings.load();
      if (!cfg.hasToken || validatePersonalServerUrl(cfg.baseUrl) != null) {
        return (
          l?.pserverNeedsSetup ?? 'Save a server address and a token first',
          true,
        );
      }
    }
    await _sync.settings.save(enabled: on);
    return ('', false);
  }

  Future<(String, bool)> _uploadNow(AppLocalizations? l) async {
    final r = await _sync.runPass();
    if (!r.ran) {
      return (
        l?.pserverNeedsSetup ?? 'Save a server address and a token first',
        true,
      );
    }
    final done =
        l?.pserverPassDone(r.uploaded, r.pruned) ??
        'Uploaded ${r.uploaded}, removed ${r.pruned} from this phone';
    return r.error == null
        ? (done, false)
        : ('$done. ${_err(l, r.error!)}', true);
  }

  Future<(String, bool)> _restore(AppLocalizations? l) async {
    final r = await _sync.restoreFromServer();
    if (r.error == 'not_configured') {
      return (
        l?.pserverNeedsSetup ?? 'Save a server address and a token first',
        true,
      );
    }
    final done =
        l?.pserverRestoreDone(r.listed, r.restored, r.known, r.skipped) ??
        '${r.listed} on the server: ${r.restored} added back, ${r.known} '
            'already known, ${r.skipped} skipped';
    return r.error == null
        ? (done, false)
        : ('$done. ${_err(l, r.error!)}', true);
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    final s = _status;
    final cfg = s?.config ?? PersonalServerConfig.off;
    final run = s?.run;
    return Scaffold(
      backgroundColor: p.bg,
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: S.x4),
            child: NavBar(l?.pserverRowTitle ?? 'Personal server'),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(S.x4, 0, S.x4, S.x10),
              children: [
                if (_busy) ...[
                  const SizedBox(height: S.x3),
                  Center(child: CircularProgressIndicator(color: p.on(C.blue))),
                ],
                if (_note != null && _note!.isNotEmpty) ...[
                  const SizedBox(height: S.x3),
                  StatusCard(
                    _noteFailed
                        ? (l?.dataThatDidNotWork ?? 'That did not work')
                        : (l?.actionDone ?? 'Done'),
                    _note!,
                    icon: _noteFailed
                        ? LucideIcons.triangleAlert
                        : LucideIcons.check,
                  ),
                ],
                const SizedBox(height: S.x3),
                Text(
                  l?.pserverIntro(kPersonalServerLocalSubstrateDays) ??
                      'When this is on, archive days older than '
                          '$kPersonalServerLocalSubstrateDays days are uploaded '
                          'to a server you run on your own tailnet, checked '
                          'there, and only then removed from this phone. They '
                          'are fetched back and checked again when the app '
                          'needs them. Nothing is sent anywhere else, and '
                          'nothing is sent while this is off.',
                  style: F.cap.copyWith(color: p.ink3),
                ),
                const SizedBox(height: S.x4),
                settingsGroup(c, l?.pserverSetupGroup ?? 'Server', [
                  SetRow(
                    LucideIcons.server,
                    C.blue,
                    l?.pserverEnable ?? 'Use my personal server',
                    chevron: false,
                    onTap: _busy || s == null
                        ? null
                        : () => _run(() => _toggle(l, !cfg.enabled)),
                    trailing: Switch(
                      value: cfg.enabled,
                      onChanged: _busy || s == null
                          ? null
                          : (v) => _run(() => _toggle(l, v)),
                    ),
                  ),
                  SetRow(
                    LucideIcons.cpu,
                    C.purple,
                    l?.pserverCompute ?? 'Process my data on this server',
                    chevron: false,
                    trailing: Switch(
                      value: _compute ?? false,
                      onChanged: _compute == null
                          ? null
                          : (v) async {
                              await ServerCompute.setEnabled(v);
                              if (mounted) setState(() => _compute = v);
                            },
                    ),
                  ),
                  Text(
                    l?.pserverComputeNote ??
                        'Workout detection runs on your server and the app '
                            'shows its result. If the server cannot be '
                            'reached, this phone works it out itself.',
                    style: F.cap.copyWith(color: p.ink3),
                  ),
                  const SizedBox(height: S.x2),
                  FieldText(
                    controller: _url,
                    label: l?.pserverUrl ?? 'Server address',
                    hint: l?.pserverUrlHint ??
                        'https://machine.tailnet.ts.net:8771',
                    keyboard: TextInputType.url,
                    autofillHints: const [AutofillHints.url],
                    errorText: _urlError,
                    onChanged: (_) {
                      if (_urlError != null) setState(() => _urlError = null);
                    },
                  ),
                  const SizedBox(height: S.x3),
                  FieldText(
                    controller: _token,
                    label: l?.pserverToken ?? 'Access token',
                    hint: cfg.hasToken
                        ? (l?.pserverTokenSaved ??
                            'A token is saved. Type a new one to replace it')
                        : '',
                    obscure: true,
                  ),
                  const SizedBox(height: S.x2),
                  SetRow(LucideIcons.save, C.green, l?.pserverSave ?? 'Save',
                      onTap: _busy ? null : () => _run(() => _save(l))),
                  SetRow(LucideIcons.plugZap, C.teal,
                      l?.pserverTest ?? 'Test connection',
                      onTap: _busy ? null : () => _run(() => _test(l))),
                ]),
                const SizedBox(height: S.x5),
                settingsGroup(c, l?.pserverStatusGroup ?? 'Status', [
                  SetRow(LucideIcons.cloudUpload, C.blue,
                      l?.pserverUploaded ?? 'Uploaded',
                      value: '${s?.uploaded ?? 0}', chevron: false),
                  SetRow(LucideIcons.hardDrive, C.purple,
                      l?.pserverPruned ?? 'Removed from this phone',
                      value: '${s?.pruned ?? 0}', chevron: false),
                  if ((s?.pendingDelete ?? 0) > 0)
                    SetRow(LucideIcons.trash2, C.orange,
                        l?.pserverPendingDelete ??
                            'Deletions waiting for the server',
                        value: '${s!.pendingDelete}', chevron: false),
                  SetRow(LucideIcons.clock, C.n500,
                      l?.pserverLastRun ?? 'Last run',
                      value: run?.lastRunMs == null
                          ? (l?.dataNever ?? 'Never')
                          : _stamp(DateTime.fromMillisecondsSinceEpoch(
                              run!.lastRunMs!)),
                      chevron: false),
                  SetRow(LucideIcons.triangleAlert,
                      run?.lastError == null ? C.n500 : C.orange,
                      l?.pserverLastError ?? 'Last error',
                      value: run?.lastError ?? (l?.pserverNoError ?? 'None'),
                      chevron: false),
                  SetRow(LucideIcons.refreshCw, C.teal,
                      l?.pserverUploadNow ?? 'Upload now',
                      onTap: _busy || !cfg.usable
                          ? null
                          : () => _run(() => _uploadNow(l))),
                  SetRow(LucideIcons.cloudDownload, C.blue,
                      l?.pserverRestore ?? 'Restore from server',
                      key: const ValueKey('pserver-restore'),
                      onTap: _busy || !cfg.usable
                          ? null
                          : () => _run(() => _restore(l))),
                ]),
                const SizedBox(height: S.x2),
                Text(
                  l?.pserverRestoreNote ??
                      'Lost this phone’s data, or restored an older backup? '
                          'Restore from server finds the days your server '
                          'holds so the app can fetch them back when it needs '
                          'them. Nothing is downloaded until then.',
                  style: F.cap.copyWith(color: p.ink3),
                ),
                if (!cfg.enabled && (s?.pruned ?? 0) > 0) ...[
                  const SizedBox(height: S.x4),
                  Text(
                    l?.pserverOffNote(s!.pruned) ??
                        '${s!.pruned} archive days live only on your server. '
                            'While this is off, the app treats them as missing.',
                    style: F.cap.copyWith(color: p.ink3),
                  ),
                ],
              ],
            ),
          ),
        ]),
      ),
    );
  }
}

String _stamp(DateTime t) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${t.year}-${two(t.month)}-${two(t.day)} ${formatClockOf(t)}';
}
