// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:html' as html;
import 'dart:ui_web' as ui_web;
import 'package:flutter/material.dart';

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
  late String _viewId;
  late html.IFrameElement _iframe;

  @override
  void initState() {
    super.initState();
    _registerView();
  }

  void _registerView() {
    _viewId = 'replica-preview-${DateTime.now().microsecondsSinceEpoch}-${widget.reloadToken}';
    _iframe = html.IFrameElement()
      ..style.border = 'none'
      ..style.width = '100%'
      ..style.height = '100%'
      ..style.backgroundColor = '#0B1020'
      ..srcdoc = widget.htmlContent;
    ui_web.platformViewRegistry.registerViewFactory(_viewId, (int _) => _iframe);
  }

  @override
  void didUpdateWidget(covariant LiveHtmlPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.htmlContent != widget.htmlContent ||
        oldWidget.reloadToken != widget.reloadToken) {
      _iframe.srcdoc = widget.htmlContent;
    }
  }

  @override
  Widget build(BuildContext context) {
    return HtmlElementView(viewType: _viewId);
  }
}
