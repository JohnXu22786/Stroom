#!/usr/bin/env python3
import pathlib,subprocess
for variant, rev in [('before','1f8438c2'),('after','6144539c')]:
 s=subprocess.check_output(['git','show',rev+':lib/pages/mermaid_chart_page.dart'],text=True)
 marker='    super.initState();\n'
 assert s.count(marker)==1
 s=s.replace(marker,marker+'''    Future.delayed(const Duration(seconds: 5), () {
      if (!mounted) return;
      debugPrint('EXPERIMENT_SWITCH_PREVIEW');
      setState(() => _editorMode = EditorMode.preview);
    });
''')
 s=s.replace('onWebViewCreated: (ctrl) {', "onWebViewCreated: (ctrl) {\n              debugPrint('EXPERIMENT_WEBVIEW_CREATED');")
 s=s.replace('onLoadStop: (ctrl, url) {', "onLoadStop: (ctrl, url) {\n              debugPrint('EXPERIMENT_LOAD_STOP');")
 pathlib.Path('lib/pages/history_342_'+variant+'.dart').write_text(s)
