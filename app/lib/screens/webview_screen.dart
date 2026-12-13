import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../main.dart';
import '../native.dart';

/// Built-in browser. The user opens the site here (it passes the site's
/// browser check / the user logs in normally); on "Done" the app takes over
/// this browser session's cookies, User-Agent and mirror address.
class WebViewScreen extends StatefulWidget {
  final String url;
  const WebViewScreen({super.key, required this.url});

  @override
  State<WebViewScreen> createState() => _WebViewScreenState();
}

class _WebViewScreenState extends State<WebViewScreen> {
  late final WebViewController _ctl;
  int _progress = 0;
  String _currentUrl = '';
  String _title = '';

  @override
  void initState() {
    super.initState();
    _currentUrl = widget.url;
    _ctl = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(NavigationDelegate(
        onProgress: (p) => setState(() => _progress = p),
        onUrlChange: (c) {
          if (c.url != null) setState(() => _currentUrl = c.url!);
        },
        onPageFinished: (url) async {
          final t = await _ctl.getTitle();
          if (mounted) {
            setState(() {
              _currentUrl = url;
              _title = t ?? '';
            });
          }
        },
      ))
      ..loadRequest(Uri.parse(widget.url));
  }

  bool get _looksBlocked =>
      _title.contains('не бот') || _title == 'Just a moment...' || _title.startsWith('Вход на');

  Future<void> _done() async {
    final url = await _ctl.currentUrl() ?? _currentUrl;
    final cookies = await Native.getCookies(url);
    String ua = '';
    try {
      final r = await _ctl.runJavaScriptReturningResult('navigator.userAgent');
      ua = '$r';
      if (ua.startsWith('"') && ua.endsWith('"')) ua = ua.substring(1, ua.length - 1);
    } catch (_) {}
    await app.importBrowserSession(finalUrl: url, cookieHeader: cookies, userAgent: ua);
    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _ctl.canGoBack()) {
          _ctl.goBack();
        } else if (context.mounted) {
          Navigator.of(context).pop(false);
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_title.isEmpty ? 'Browser' : _title, overflow: TextOverflow.ellipsis),
              Text(Uri.tryParse(_currentUrl)?.host ?? '',
                  style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
          actions: [
            IconButton(icon: const Icon(Icons.refresh), onPressed: () => _ctl.reload()),
            TextButton(onPressed: _done, child: const Text('DONE')),
          ],
          bottom: _progress < 100
              ? PreferredSize(
                  preferredSize: const Size.fromHeight(2),
                  child: LinearProgressIndicator(value: _progress / 100, minHeight: 2),
                )
              : null,
        ),
        body: Column(
          children: [
            MaterialBanner(
              content: Text(_looksBlocked
                  ? 'Wait for the check to finish, or log in if asked. Then tap DONE.'
                  : 'When the site has opened (and you are logged in, if needed), tap DONE.'),
              actions: [TextButton(onPressed: _done, child: const Text('DONE'))],
            ),
            Expanded(child: WebViewWidget(controller: _ctl)),
          ],
        ),
      ),
    );
  }
}
