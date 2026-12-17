import 'package:flutter/material.dart';

import '../app_state.dart';
import '../main.dart';
import '../native.dart';
import '../updater.dart';
import '../widgets/update_dialog.dart';
import '../widgets/common.dart';
import '../widgets/tv_focus.dart';
import '../widgets/tv_text_field.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final _origin = TextEditingController(text: app.origin);
  late final _prio = TextEditingController(text: app.priorityText);
  late final _nonPrio = TextEditingController(text: app.nonPriorityText);

  void _snack(String s) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));

  Future<void> _loginDialog() async {
    final email = TextEditingController();
    final pass = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Log in'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TvTextField(controller: email, decoration: const InputDecoration(labelText: 'Login / e-mail')),
          TvTextField(
            controller: pass,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'Password'),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Log in')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await app.login(email.text.trim(), pass.text);
      _snack('Logged in');
    } catch (e) {
      _snack('$e');
    }
  }

  Future<void> _cookieDialog() async {
    final id = TextEditingController();
    final hash = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Set account cookies'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TvTextField(controller: id, decoration: const InputDecoration(labelText: 'dle_user_id')),
          TvTextField(controller: hash, decoration: const InputDecoration(labelText: 'dle_password')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
        ],
      ),
    );
    if (ok == true && id.text.isNotEmpty) {
      await app.setManualCookies(id.text.trim(), hash.text.trim());
      _snack('Cookies saved');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListenableBuilder(
        listenable: app,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text('Mirror', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            TvTextField(
              controller: _origin,
              title: 'Mirror',
              keyboardType: TextInputType.url,
              decoration: InputDecoration(
                border: const OutlineInputBorder(),
                hintText: kDefaultOrigin,
                suffixIcon: IconButton(
                  icon: const Icon(Icons.check),
                  onPressed: () async {
                    await app.setOrigin(_origin.text.isEmpty ? kDefaultOrigin : _origin.text);
                    _origin.text = app.origin;
                    _snack('Mirror set to ${app.origin}');
                  },
                ),
              ),
            ),
            const SizedBox(height: 8),
            FilledButton.tonalIcon(
              icon: const Icon(Icons.verified_user_outlined),
              label: const Text('Open site in built-in browser'),
              onPressed: () async {
                if (await openVerification(context)) {
                  _origin.text = app.origin;
                  _snack('Browser session imported (${app.origin})');
                }
              },
            ),
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                'Many mirrors show a browser check or require an account. Open the site, '
                'wait for it to load (log in if asked) and tap DONE. The app then uses that session.',
                style: TextStyle(fontSize: 12),
              ),
            ),
            const Divider(height: 32),
            Text('Account', style: Theme.of(context).textTheme.titleMedium),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(app.session.isLoggedIn ? Icons.person : Icons.person_outline),
              title: Text(app.session.isLoggedIn
                  ? 'Logged in (user id ${app.session.cookies['dle_user_id']})'
                  : 'Not logged in'),
              subtitle: Text('${app.session.cookies.length} cookies stored'),
            ),
            Wrap(spacing: 8, runSpacing: 8, children: [
              OutlinedButton(onPressed: _loginDialog, child: const Text('Log in')),
              OutlinedButton(onPressed: _cookieDialog, child: const Text('Set cookies')),
              OutlinedButton(
                onPressed: () async {
                  await app.logout();
                  try {
                    await Native.clearCookies();
                  } catch (_) {}
                  _snack('Session cleared');
                },
                child: const Text('Clear session'),
              ),
            ]),
            const Divider(height: 32),
            Text('Playback', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            DropdownButtonFormField<String?>(
              initialValue: app.preferredQuality,
              decoration: const InputDecoration(
                labelText: 'Preferred quality',
                border: OutlineInputBorder(),
              ),
              items: const [
                DropdownMenuItem(value: null, child: Text('Highest available')),
                DropdownMenuItem(value: '360p', child: Text('360p')),
                DropdownMenuItem(value: '480p', child: Text('480p')),
                DropdownMenuItem(value: '720p', child: Text('720p')),
                DropdownMenuItem(value: '1080p', child: Text('1080p')),
              ],
              onChanged: app.setPreferredQuality,
            ),
            FocusRing(
              child: SwitchListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 8),
              value: app.textureRendering,
              title: const Text('Compatibility rendering'),
              subtitle: const Text(
                'Draw the app through a TextureView. Try this if the app freezes after '
                'leaving the player (e.g. in macapk). Restart the app to apply.',
              ),
              onChanged: (v) async {
                await app.setTextureRendering(v);
                if (!mounted) return;
                setState(() {});
                _snack('Restart the app to apply');
              },
            ),
            ),
            const Divider(height: 32),
            Text('Translators priority', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            TvTextField(
              controller: _prio,
              decoration: const InputDecoration(
                labelText: 'Preferred translator ids (comma separated)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            TvTextField(
              controller: _nonPrio,
              decoration: const InputDecoration(
                labelText: 'Least preferred translator ids',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(
                onPressed: () async {
                  await app.setPriorities(_prio.text, _nonPrio.text);
                  _snack('Saved');
                },
                child: const Text('Save priorities'),
              ),
            ),
            const Divider(height: 32),
            Text('Updates', style: Theme.of(context).textTheme.titleMedium),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.info_outline),
              title: Text('Installed: $buildLabel'),
              subtitle: const Text('Builds come from github.com/$kUpdateRepo releases'),
            ),
            FocusRing(
              child: SwitchListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                value: app.autoUpdateCheck,
                title: const Text('Check for updates on start'),
                onChanged: app.setAutoUpdateCheck,
              ),
            ),
            const SizedBox(height: 8),
            FilledButton.tonalIcon(
              icon: const Icon(Icons.system_update),
              label: const Text('Check for updates'),
              onPressed: () => checkForUpdateManually(context),
            ),
            const Divider(height: 32),
            OutlinedButton.icon(
              icon: const Icon(Icons.delete_outline),
              label: const Text('Clear watch history'),
              onPressed: () async {
                await app.clearHistory();
                _snack('History cleared');
              },
            ),
          ],
        ),
      ),
    );
  }
}
