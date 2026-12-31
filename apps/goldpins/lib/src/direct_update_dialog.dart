// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:flutter/widgets.dart';

import '../l10n/app_localizations.dart';
import 'controls.dart';
import 'direct_update.dart';
import 'theme.dart';

Future<void> showDirectUpdateDialog(
  BuildContext context, {
  DirectUpdateService? service,
  UpdateAvailable? initialUpdate,
}) {
  final updater = service ?? DirectUpdateService();
  return showGoldpinsDialog<void>(
    context: context,
    title: AppLocalizations.of(context).updateTitle,
    maxWidth: 420,
    content: _DirectUpdateBody(service: updater, initialUpdate: initialUpdate),
    actions: const [],
  );
}

enum _UpdatePhase { checking, upToDate, available, downloading, opened, failed }

class _DirectUpdateBody extends StatefulWidget {
  const _DirectUpdateBody({required this.service, this.initialUpdate});

  final DirectUpdateService service;
  final UpdateAvailable? initialUpdate;

  @override
  State<_DirectUpdateBody> createState() => _DirectUpdateBodyState();
}

class _DirectUpdateBodyState extends State<_DirectUpdateBody> {
  _UpdatePhase _phase = _UpdatePhase.checking;
  UpdateManifest? _manifest;
  UpdateAsset? _asset;
  UpdateErrorCode? _error;
  int _received = 0;
  int? _total;
  bool _cancelled = false;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialUpdate;
    if (initial != null) {
      _manifest = initial.manifest;
      _asset = initial.asset;
      _total = initial.asset.size;
      _phase = _UpdatePhase.available;
    } else {
      _check();
    }
  }

  @override
  void dispose() {
    _cancelled = true;
    super.dispose();
  }

  Future<void> _check() async {
    setState(() {
      _phase = _UpdatePhase.checking;
      _error = null;
    });
    final result = await widget.service.checkForUpdate();
    if (!mounted) return;
    switch (result) {
      case UpdateUpToDate():
        setState(() => _phase = _UpdatePhase.upToDate);
      case UpdateAvailable(:final manifest, :final asset):
        setState(() {
          _manifest = manifest;
          _asset = asset;
          _total = asset.size;
          _phase = _UpdatePhase.available;
        });
      case UpdateCheckFailed(:final code):
        setState(() {
          _error = code;
          _phase = _UpdatePhase.failed;
        });
    }
  }

  Future<void> _downloadAndInstall() async {
    final asset = _asset;
    if (asset == null) return;
    _cancelled = false;
    setState(() {
      _phase = _UpdatePhase.downloading;
      _received = 0;
      _total = asset.size;
      _error = null;
    });
    try {
      final file = await widget.service.downloadAndVerify(
        asset,
        onProgress: (received, total) {
          if (!mounted) return;
          setState(() {
            _received = received;
            _total = total;
          });
        },
        isCancelled: () => _cancelled,
      );
      if (!mounted) return;
      final opened = await widget.service.openInstaller(file);
      if (!mounted) return;
      if (opened) {
        setState(() => _phase = _UpdatePhase.opened);
      } else {
        setState(() {
          _error = UpdateErrorCode.installFailed;
          _phase = _UpdatePhase.failed;
        });
      }
    } on UpdateErrorCode catch (code) {
      if (!mounted || _cancelled) return;
      setState(() {
        _error = code;
        _phase = _UpdatePhase.failed;
      });
    }
  }

  Future<void> _openReleasePage() async {
    final opened = await widget.service.openReleasePage(_manifest?.releaseUrl);
    if (!mounted) return;
    if (opened) {
      Navigator.of(context).pop();
    } else {
      setState(() {
        _error = UpdateErrorCode.installFailed;
        _phase = _UpdatePhase.failed;
      });
    }
  }

  String _errorMessage(AppLocalizations l10n, UpdateErrorCode code) => switch (code) {
    UpdateErrorCode.checksumMismatch => l10n.updateErrorChecksum,
    UpdateErrorCode.installFailed => l10n.updateErrorInstall,
    _ => l10n.updateErrorNetwork,
  };

  String _formatSize(int bytes) {
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    if (bytes >= 1024) {
      return '${(bytes / 1024).toStringAsFixed(0)} KB';
    }
    return '$bytes B';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final p = GoldpinsPalette.of(context);
    final total = _total;
    final progress = total != null && total > 0 ? (_received / total).clamp(0.0, 1.0) : null;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        switch (_phase) {
          _UpdatePhase.checking => Row(
            children: [
              const GoldpinsSpinner(size: 16),
              const SizedBox(width: 12),
              Expanded(child: Text(l10n.updateChecking, style: TextStyle(fontSize: 13.5, color: p.ink))),
            ],
          ),
          _UpdatePhase.upToDate => Text(
            l10n.updateUpToDate(widget.service.currentVersion),
            style: TextStyle(fontSize: 13.5, color: p.ink, height: 1.4),
          ),
          _UpdatePhase.available => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l10n.updateAvailable(_manifest!.version),
                style: TextStyle(fontSize: 13.5, color: p.ink, height: 1.4),
              ),
              if (widget.service.isPortableMode) ...[
                const SizedBox(height: 8),
                Text(
                  l10n.updatePortableHint,
                  style: TextStyle(fontSize: 12.5, color: p.inkSecondary, height: 1.4),
                ),
              ] else if (_asset?.size case final int sz) ...[
                const SizedBox(height: 6),
                Text(_formatSize(sz), style: monoTabular(TextStyle(fontSize: 12, color: p.inkSecondary))),
              ],
            ],
          ),
          _UpdatePhase.downloading => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.updateDownloading, style: TextStyle(fontSize: 13.5, color: p.ink)),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: Container(
                  height: 6,
                  color: p.surfaceMuted,
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: progress ?? 0.35,
                    child: Container(color: p.accent),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                total != null ? '${_formatSize(_received)} / ${_formatSize(total)}' : _formatSize(_received),
                style: monoTabular(TextStyle(fontSize: 12, color: p.inkSecondary)),
              ),
            ],
          ),
          _UpdatePhase.opened => Text(
            l10n.updateOpened,
            style: TextStyle(fontSize: 13.5, color: p.ink, height: 1.4),
          ),
          _UpdatePhase.failed => Text(
            _errorMessage(l10n, _error ?? UpdateErrorCode.network),
            style: TextStyle(fontSize: 13.5, color: p.danger, height: 1.4),
          ),
        },
        const SizedBox(height: 20),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            if (_phase == _UpdatePhase.downloading)
              GoldpinsButton(
                label: l10n.cancel,
                variant: GoldpinsButtonVariant.ghost,
                size: GoldpinsControlSize.sm,
                onPressed: () {
                  _cancelled = true;
                  Navigator.of(context).pop();
                },
              )
            else ...[
              GoldpinsButton(
                label: _phase == _UpdatePhase.available ? l10n.cancel : l10n.close,
                variant: GoldpinsButtonVariant.ghost,
                size: GoldpinsControlSize.sm,
                onPressed: () => Navigator.of(context).pop(),
              ),
              if (_phase == _UpdatePhase.available) ...[
                const SizedBox(width: 8),
                GoldpinsButton(
                  label: widget.service.isPortableMode
                      ? l10n.updateOpenReleasePage
                      : l10n.updateDownloadInstall,
                  variant: GoldpinsButtonVariant.primary,
                  size: GoldpinsControlSize.sm,
                  onPressed: widget.service.isPortableMode ? _openReleasePage : _downloadAndInstall,
                ),
              ],
            ],
          ],
        ),
      ],
    );
  }
}
