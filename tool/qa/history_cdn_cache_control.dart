import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
const html = '''<!doctype html><html><head><meta name="viewport" content="width=device-width, initial-scale=1">
<style>body { font-family: sans-serif; } #status { padding: 8px; }</style>
<script crossorigin="anonymous" integrity="sha384-FXx1gSxYlEEAPc5VX4N06NxRCvdXvcgin91FfznWee55F3UmKpdyKhXkK5QNznf9" src="https://cdn.jsdelivr.net/gh/JohnXu22786/Stroom@6f0fdbb8b402b6800f6e7975b5a5ec768507fc41/assets/vendor/mermaid.min.js" onerror="console.log('CACHE_SCRIPT_ERROR')"></script>
</head><body><div id="status">LOADING</div><pre class="mermaid" id="diagram">graph TD
A[Start] --> B[Done]</pre><script>
try { mermaid.initialize({startOnLoad:false}); mermaid.run({nodes:[document.getElementById('diagram')]}).then(function(){ document.getElementById('status').textContent='RENDERED'; console.log('CACHE_RENDERED'); }).catch(function(e){ document.getElementById('status').textContent='RENDER ERROR '+e; }); }
catch(e) { document.getElementById('status').textContent='INIT ERROR '+e; console.log('CACHE_INIT_ERROR '+e); }
</script></body></html>''';
void main() => runApp(const MaterialApp(home: Control()));
class Control extends StatelessWidget {
 const Control({super.key});
 @override Widget build(BuildContext context) => Scaffold(body: SafeArea(child: InAppWebView(
  initialData: InAppWebViewInitialData(data: html, mimeType: 'text/html', encoding: 'utf8'),
  initialSettings: InAppWebViewSettings(javaScriptEnabled: true, cacheEnabled: true),
  onConsoleMessage: (_, message) => debugPrint('CACHE_CONSOLE ${message.message}'),
  onLoadStop: (controller, _) { Future.delayed(const Duration(seconds: 18), () async {
   final result = await controller.evaluateJavascript(source: "JSON.stringify({status:document.querySelector('#status').textContent,svg:!!document.querySelector('#diagram svg'),text:document.querySelector('#diagram').textContent})");
   debugPrint('CACHE_RESULT_$result');
  }); },
 )));
}
