"""Adds a print to each web view callback of the SDK, for the traced probe job only.

The lines go to the unified log and to a file in the app's temporary folder. Addresses
are cut at the query, so no session data is logged. Scratch tooling: it runs in the
probe workflow and its result is never committed.
"""
import io

PATH = 'lib/src/ui/payment_web_view.dart'
source = io.open(PATH, encoding='utf-8').read()


def replace(old, new):
    global source
    assert source.count(old) == 1, (old, source.count(old))
    source = source.replace(old, new)


replace("import 'dart:io' show Platform;", "import 'dart:io';")
replace(
    "      await _controller.setNavigationDelegate(\n        NavigationDelegate(\n",
    "      probeTrace('load: start');\n"
    "      await _controller.setNavigationDelegate(\n        NavigationDelegate(\n"
    "          onProgress: (progress) => probeTrace('onProgress $progress'),\n",
)
replace(
    "      if (widget.clearsWebData) await PaymentWebView.clearWebData(_controller);\n",
    "      probeTrace('load: clearing');\n"
    "      if (widget.clearsWebData) await PaymentWebView.clearWebData(_controller);\n"
    "      probeTrace('load: cleared');\n",
)
replace(
    "      await _controller.loadRequest(widget.pageURL);\n",
    "      probeTrace('load: loadRequest', widget.pageURL.toString());\n"
    "      await _controller.loadRequest(widget.pageURL);\n"
    "      probeTrace('load: loadRequest returned');\n",
)
replace(
    "  FutureOr<NavigationDecision> _decide(NavigationRequest request) {\n",
    "  FutureOr<NavigationDecision> _decide(NavigationRequest request) {\n"
    "    probeTrace('onNavigationRequest main=${request.isMainFrame}', request.url);\n",
)
replace(
    "  void _pageStarted(String url) {\n",
    "  void _pageStarted(String url) {\n    probeTrace('onPageStarted', url);\n",
)
replace(
    "  void _urlChanged(String? url) {\n",
    "  void _urlChanged(String? url) {\n    probeTrace('onUrlChange', url);\n",
)
replace(
    "  void _pageFinished(String url) {\n",
    "  void _pageFinished(String url) {\n    probeTrace('onPageFinished', url);\n",
)
replace(
    "  void _httpError(HttpResponseError error) {\n",
    "  void _httpError(HttpResponseError error) {\n"
    "    probeTrace('onHttpError ${error.response?.statusCode}');\n",
)
replace(
    "  void _resourceError(WebResourceError error) {\n",
    "  void _resourceError(WebResourceError error) {\n"
    "    probeTrace(\n"
    "      'onWebResourceError ${error.errorCode} ${error.errorType} '\n"
    "      'main=${error.isForMainFrame} ${error.description}',\n"
    "    );\n",
)
replace(
    "  void _finish(PageOutcome outcome) {\n",
    "  void _finish(PageOutcome outcome) {\n    probeTrace('finish ${outcome.runtimeType}');\n",
)

source += """
/// Probe only: one line per web view event.
void probeTrace(String event, [String? url]) {
  final address = url == null ? '' : ' ${url.split('?').first}';
  final line = '${DateTime.now().toIso8601String()} hesabe-probe $event$address';
  debugPrint(line);
  try {
    File('${Directory.systemTemp.path}/hesabe-probe.log')
        .writeAsStringSync('$line\\n', mode: FileMode.append, flush: true);
  } catch (_) {
    // The print above is enough.
  }
}
"""

io.open(PATH, 'w', encoding='utf-8', newline='\n').write(source)
print('traced', PATH)
