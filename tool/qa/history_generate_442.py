#!/usr/bin/env python3
import pathlib,subprocess
for variant,rev in [('before','4b7e37c8'),('after','23e922a8')]:
 s=subprocess.check_output(['git','show',rev+':lib/widgets/markdown_extensions.dart'],text=True)
 needle="    return MermaidRenderWidget(mermaidCode: code);"
 assert s.count(needle)==1
 s=s.replace(needle,"    debugPrint('EXPERIMENT_MERMAID_WIDGET');\n"+needle)
 if variant=='after':
  needle='      return CodeBlockSourceView(code: code);'
  assert s.count(needle)==1
  s=s.replace(needle,"      debugPrint('EXPERIMENT_STREAM_SOURCE');\n"+needle)
 pathlib.Path(f'lib/widgets/history_442_{variant}.dart').write_text(s)
