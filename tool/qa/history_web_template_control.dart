import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
const fix = String.fromEnvironment('FIX');
void main() => runApp(const MaterialApp(home: Control()));
class Control extends StatefulWidget { const Control({super.key}); @override State<Control> createState() => _ControlState(); }
class _ControlState extends State<Control> {
 String? html; String? variant;
 Future<void> load(String selected) async {
  debugPrint('CONTROL_SELECTED_$selected');
  final template = await rootBundle.loadString('assets/vendor/history_${fix}_$selected.html');
  final js = await rootBundle.load('assets/vendor/mermaid-control.js');
  final data = js.buffer.asUint8List(js.offsetInBytes, js.lengthInBytes);
  final result = template.replaceAll('EXPERIMENT_BASE64', base64Encode(data));
  if (!mounted) return;
  setState(() { variant = selected; html = result; });
 }
 @override Widget build(BuildContext context) => Scaffold(body: SafeArea(child: Column(children: [
  Row(children: [TextButton(onPressed: () => load('before'), child: const Text('BEFORE')), TextButton(onPressed: () => load('after'), child: const Text('AFTER'))]),
  if (html != null) Expanded(child: InAppWebView(
   key: ValueKey(variant), initialData: InAppWebViewInitialData(data: html!, mimeType: 'text/html', encoding: 'utf8'),
   initialSettings: InAppWebViewSettings(javaScriptEnabled: true),
   onConsoleMessage: (_, message) => debugPrint('TEMPLATE_CONSOLE ${message.message}'),
   onLoadStop: (controller, _) { final selected = variant; Future.delayed(const Duration(seconds: 22), () async {
    if (!mounted || variant != selected) return;
    final result = await controller.evaluateJavascript(source: "JSON.stringify({hint:document.querySelector('#loading-hint') ? getComputedStyle(document.querySelector('#loading-hint')).display : 'removed',error:(document.querySelector('.error-message')||{}).textContent||'',svg:!!document.querySelector('#mermaid-code svg')})");
    debugPrint('TEMPLATE_RESULT_${selected}_$result');
   }); },
  )),
 ])));
}
