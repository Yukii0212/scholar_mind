import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// Renders an Office document (e.g. .pptx) via Google Docs Viewer, since
/// there's no native Flutter renderer for OOXML slides.
///
/// This sends the URL from [loadFileUrl] to Google and requires an
/// internet connection — [onOpenExternally] is offered as a fallback for
/// offline use or when the viewer itself fails to load. The viewer page
/// often loads "successfully" (HTTP-wise) while showing its own error
/// message for a file it can't preview, so [_pageShowsError] inspects the
/// loaded page's text for that case too, not just network-level failures.
class OfficeDocumentViewerScreen extends StatefulWidget {
  const OfficeDocumentViewerScreen({
    super.key,
    required this.loadFileUrl,
    required this.title,
    required this.onOpenExternally,
  });

  final Future<String> Function() loadFileUrl;
  final String title;
  final Future<void> Function() onOpenExternally;

  @override
  State<OfficeDocumentViewerScreen> createState() =>
      _OfficeDocumentViewerScreenState();
}

class _OfficeDocumentViewerScreenState
    extends State<OfficeDocumentViewerScreen> {
  WebViewController? _controller;
  int _loadAttempt = 0;

  bool _isLoading = true;
  bool _hasError = false;

  @override
  void initState() {
    super.initState();
    _loadPreview();
  }

  Future<void> _loadPreview() async {
    final attempt = ++_loadAttempt;

    try {
      final fileUrl =
          await widget.loadFileUrl().timeout(const Duration(seconds: 15));
      if (!mounted) return;

      final controller = WebViewController();
      await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
      await controller.setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) async {
            final hasError = await _pageShowsError(controller);

            if (!mounted || attempt != _loadAttempt || _hasError) return;

            setState(() {
              _isLoading = false;
              _hasError = hasError;
            });
          },
          onWebResourceError: (error) {
            if (error.isForMainFrame != false) _showPreviewError(attempt);
          },
        ),
      );
      if (!mounted) return;

      setState(() => _controller = controller);
      await controller.loadRequest(
        Uri.https('docs.google.com', '/viewer', {
          'url': fileUrl,
          'embedded': 'true',
        }),
      );
    } catch (_) {
      _showPreviewError(attempt);
    }
  }

  void _showPreviewError(int attempt) {
    if (!mounted || attempt != _loadAttempt) return;
    setState(() {
      _isLoading = false;
      _hasError = true;
    });
  }

  // The viewer page frequently loads fine at the HTTP level while showing
  // its own "can't preview this" message, so a plain onWebResourceError
  // check misses it — this inspects the rendered page's own text instead.
  Future<bool> _pageShowsError(WebViewController controller) async {
    try {
      final result = await controller.runJavaScriptReturningResult(
        'document.body ? document.body.innerText.toLowerCase() : ""',
      );

      final text = result.toString();

      const errorPhrases = [
        'file not found',
        'not publicly accessible',
        "couldn't preview",
        'cannot preview',
        'no preview available',
        "can't display",
        "can't open this file",
        'unable to display',
        'unable to load',
      ];

      return errorPhrases.any(text.contains);
    } catch (_) {
      return false;
    }
  }

  void _retry() {
    setState(() {
      _isLoading = true;
      _hasError = false;
      _controller = null;
    });

    _loadPreview();
  }

  Future<void> _openExternally() async {
    try {
      await widget.onOpenExternally();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Could not open the file. Check that it is downloaded and that '
            'a compatible app is installed.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    // Same reasoning as PdfViewerScreen: the platform-view-backed WebView
    // doesn't tolerate the transient layout pass an interactive
    // edge-swipe/predictive-back gesture puts this route through.
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) {
          Navigator.of(context).pop(result);
        }
      },
      child: Scaffold(
        // The Android WebView doesn't handle being resized by Flutter's
        // own keyboard-avoidance while one of its own text inputs (e.g.
        // the viewer's page-number field) has focus — the resize reads
        // as a blur, so the keyboard flickers shut and the page's own
        // input handler can fire on whatever default/partial value was
        // left behind. Leaving the WebView's size alone and letting the
        // native view handle the keyboard itself avoids that.
        resizeToAvoidBottomInset: false,
        appBar: AppBar(
          title: Text(
            widget.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        body: _hasError
            ? _ErrorState(
                onRetry: _retry,
                onOpenExternally: _openExternally,
              )
            : Stack(
                children: [
                  if (controller != null) WebViewWidget(controller: controller),
                  if (_isLoading)
                    const Center(child: CircularProgressIndicator()),
                ],
              ),
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({
    required this.onRetry,
    required this.onOpenExternally,
  });

  final VoidCallback onRetry;
  final Future<void> Function() onOpenExternally;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.cloud_off_rounded, size: 48),
            const SizedBox(height: 16),
            const Text(
              "Couldn't load this document in-app. "
              'Check your connection, or open it in another app.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 12,
              runSpacing: 12,
              children: [
                OutlinedButton(
                  onPressed: onRetry,
                  child: const Text('Try again'),
                ),
                FilledButton(
                  onPressed: onOpenExternally,
                  child: const Text('Open externally'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
