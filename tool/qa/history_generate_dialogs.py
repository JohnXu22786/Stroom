#!/usr/bin/env python3
import pathlib, subprocess
root=pathlib.Path.cwd()
out=root/'lib/pages/chat/dialogs'
for fix, before, after in [('854','f79eaace','dacc660f'),('942','d31f8769','33e6ba76')]:
 for variant, revision in [('before',before),('after',after)]:
  s=subprocess.check_output(['git','show',revision+':lib/pages/chat/dialogs/mermaid_preview_dialog.dart'],text=True)
  trigger='                onWebViewCreated: (ctrl) {\n'
  assert s.count(trigger)==1
  if fix=='854':
   inject="                  debugPrint('EXPERIMENT_SUPPRESS_CREATION');\n                  if (DateTime.now().millisecondsSinceEpoch > 0) return;\n"
   s=s.replace(trigger,trigger+inject)
   loadstop='                onLoadStop: (ctrl, url) {\n'
   assert s.count(loadstop)==1
   s=s.replace(loadstop,loadstop+"                  debugPrint('EXPERIMENT_SUPPRESS_LOAD_STOP');\n                  if (DateTime.now().millisecondsSinceEpoch > 0) return;\n")
  else:
   marker='                onReceivedError: (controller, request, error) {\n'
   assert s.count(marker)==1
   start=s.index(marker)+len(marker)
   end=s.index('\n                },',start)
   body=s[start:end]
   s=s[:start]+'                  _experimentError(controller, request, error);'+s[end:]
   class_marker='    extends State<_MermaidPreviewDialogContent> {\n'
   assert s.count(class_marker)==1
   method='''
  void _experimentError(InAppWebViewController controller, WebResourceRequest request, WebResourceError error) {
'''+body+'''
  }
'''
   s=s.replace(class_marker,class_marker+method)
   inject='''                  Future.delayed(const Duration(seconds: 12), () {
                    if (!mounted) return;
                    debugPrint('EXPERIMENT_SUBRESOURCE_ERROR');
                    _experimentError(ctrl, WebResourceRequest(url: WebUri('https://example.invalid/asset.js'), isForMainFrame: false), WebResourceError(type: WebResourceErrorType.UNKNOWN, description: 'injected subresource error'));
                  });
'''
   s=s.replace(trigger,trigger+inject)
  (out/f'history_{fix}_{variant}.dart').write_text(s)
