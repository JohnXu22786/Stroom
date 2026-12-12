import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:stroom/widgets/mermaid_render_widget.dart';

const url = 'https://cdn.jsdelivr.net/npm/mermaid@11.16.1/dist/mermaid.min.js';
const expected = '18327bef70d96fb505fe7287d9f6a7362ebf07ff6576ddfaffb1a06f3e1a2954';
void main() => runApp(const MaterialApp(home: Control()));
class Control extends StatefulWidget { const Control({super.key}); @override State<Control> createState() => _ControlState(); }
class _ControlState extends State<Control> {
 String? html; String status = 'Choose source'; String? source;
 Future<void> load(String kind) async {
  setState(() { source = kind; status = 'Loading $kind'; html = null; });
  debugPrint('CONTROL_SELECTED_$kind');
  try {
   Uint8List bytes;
   if (kind == 'local') {
    final data = await rootBundle.load('assets/vendor/mermaid-control.js');
    bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
   } else {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
     final request = await client.getUrl(Uri.parse(url));
     request.headers.set(HttpHeaders.cacheControlHeader, 'no-cache');
     final response = await request.close().timeout(const Duration(seconds: 15));
     if (response.statusCode != 200) throw HttpException('HTTP ${response.statusCode}');
     final builder = BytesBuilder();
     await for (final chunk in response.timeout(const Duration(seconds: 15))) { builder.add(chunk); }
     bytes = builder.takeBytes();
    } finally { client.close(force: true); }
   }
   final hash = sha256.convert(bytes).toString();
   debugPrint('CONTROL_HASH_$kind=$hash bytes=${bytes.length}');
   if (hash != expected) throw StateError('hash mismatch $hash');
   final generated = MermaidRenderWidget.buildMermaidHtml('graph TD\nA[Start] --> B[Done]', inlineMermaidJs: utf8.decode(bytes));
   if (!mounted || source != kind) return;
   setState(() { html = generated; status = '$kind verified $hash'; });
  } catch (e) {
   debugPrint('CONTROL_ERROR_$kind=$e');
   if (mounted && source == kind) setState(() => status = '$kind failed: $e');
  }
 }
 @override Widget build(BuildContext context) => Scaffold(body: SafeArea(child: Column(children: [
  Row(children: [TextButton(onPressed: () => load('cdn'), child: const Text('CDN')), TextButton(onPressed: () => load('local'), child: const Text('LOCAL'))]),
  Text(status, maxLines: 2),
  if (html != null) Expanded(child: InAppWebView(
   key: ValueKey(source), initialData: InAppWebViewInitialData(data: html!, mimeType: 'text/html', encoding: 'utf8'),
   initialSettings: InAppWebViewSettings(javaScriptEnabled: true),
   onLoadStop: (controller, _) { final kind = source; Future.delayed(const Duration(seconds: 12), () async {
    if (!mounted || source != kind) return;
    final result = await controller.evaluateJavascript(source: "(() => {let s=document.querySelector('#mermaid-code svg');let r=s&&s.getBoundingClientRect();return !!(s&&r.width>0&&r.height>0&&s.textContent.includes('Start')&&s.textContent.includes('Done'));})()");
    debugPrint('CONTROL_RENDER_${kind}_$result');
   }); },
  )),
 ])));
}
