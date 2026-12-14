import 'package:flutter/material.dart';

import '../main.dart';
import '../updater.dart';

/// Silent check at startup: prompts only when a newer build exists that the
/// user hasn't skipped. Errors (offline, rate limit) are ignored.
Future<void> checkForUpdateOnStart(BuildContext context) async {
  try {
    final info = await Updater.fetchLatest();
    if (!info.isNewer || info.sha == app.skippedUpdate || !context.mounted) return;
    await showUpdateDialog(context, info, fromStartup: true);
  } catch (_) {}
}

/// "Check for updates" in Settings: always reports the result.
Future<void> checkForUpdateManually(BuildContext context) async {
  final messenger = ScaffoldMessenger.of(context);
  messenger.showSnackBar(const SnackBar(content: Text('Checking for updates…')));
  try {
    final info = await Updater.fetchLatest();
    messenger.hideCurrentSnackBar();
    if (!context.mounted) return;
    if (kBuildSha.isNotEmpty && !info.isNewer) {
      messenger.showSnackBar(SnackBar(content: Text('You have the latest build ($buildLabel)')));
      return;
    }
    await showUpdateDialog(context, info);
  } catch (e) {
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(content: Text('Update check failed: $e')));
  }
}

Future<void> showUpdateDialog(BuildContext context, UpdateInfo info, {bool fromStartup = false}) =>
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _UpdateDialog(info: info, fromStartup: fromStartup),
    );

class _UpdateDialog extends StatefulWidget {
  final UpdateInfo info;
  final bool fromStartup;
  const _UpdateDialog({required this.info, required this.fromStartup});

  @override
  State<_UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<_UpdateDialog> {
  bool _busy = false;
  double? _progress;
  String? _error;
  String? _apkPath;
  bool _needsPermission = false;

  Future<void> _update() async {
    setState(() {
      _busy = true;
      _error = null;
      _progress = null;
    });
    try {
      _apkPath ??= await Updater.download(widget.info, onProgress: (p) {
        if (mounted) setState(() => _progress = p);
      });
      final started = await Updater.install(_apkPath!);
      if (!mounted) return;
      if (started) {
        Navigator.pop(context);
      } else {
        // Android opened "Install unknown apps"; the user comes back and retries.
        setState(() => _needsPermission = true);
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final info = widget.info;
    final sizeMb = info.size > 0 ? ' · ${(info.size / 1048576).toStringAsFixed(1)} MB' : '';
    final known = kBuildSha.isNotEmpty;
    return AlertDialog(
      title: Text(known ? 'Update available' : 'Install latest build?'),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Installed: $buildLabel'),
        Text('Latest: ${info.sha.isEmpty ? '?' : info.sha.substring(0, info.sha.length < 7 ? info.sha.length : 7)}$sizeMb'),
        if (info.notes.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(info.notes, style: const TextStyle(fontSize: 13)),
        ],
        if (_busy) ...[
          const SizedBox(height: 16),
          LinearProgressIndicator(value: _progress),
        ],
        if (_needsPermission) ...[
          const SizedBox(height: 12),
          const Text('Allow "Install unknown apps" for Rezka, then press Install again.',
              style: TextStyle(fontSize: 13)),
        ],
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(_error!, style: const TextStyle(color: Colors.redAccent, fontSize: 13)),
        ],
      ]),
      actions: [
        if (widget.fromStartup)
          TextButton(
            onPressed: _busy
                ? null
                : () {
                    app.setSkippedUpdate(info.sha);
                    Navigator.pop(context);
                  },
            child: const Text('Skip this build'),
          ),
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('Later'),
        ),
        FilledButton(
          autofocus: true,
          onPressed: _busy ? null : _update,
          child: Text(_busy ? 'Downloading…' : 'Install'),
        ),
      ],
    );
  }
}
