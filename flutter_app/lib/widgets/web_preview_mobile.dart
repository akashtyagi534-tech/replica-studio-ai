import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

class LiveHtmlPreview extends StatefulWidget {
  final String htmlContent;
  final int reloadToken;

  const LiveHtmlPreview({
    super.key,
    required this.htmlContent,
    required this.reloadToken,
  });

  @override
  State<LiveHtmlPreview> createState() => _LiveHtmlPreviewState();
}

class _LiveHtmlPreviewState extends State<LiveHtmlPreview> {
  late final WebViewController _controller;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFF0B1020))
      ..loadHtmlString(widget.htmlContent);
  }

  @override
  void didUpdateWidget(covariant LiveHtmlPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.htmlContent != widget.htmlContent ||
        oldWidget.reloadToken != widget.reloadToken) {
      _controller.loadHtmlString(widget.htmlContent);
    }
  }

  @override
  Widget build(BuildContext context) {
    return WebViewWidget(controller: _controller);
  }
}
