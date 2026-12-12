#!/usr/bin/env python3
import pathlib,subprocess
for variant,rev in [('before','80440400'),('after','0adb7934')]:
 s=subprocess.check_output(['git','show',rev+':lib/widgets/markdown_extensions.dart'],text=True)
 for needle,label in [('      return const _MermaidLoadingWidget();','EXPERIMENT_STREAM_PLACEHOLDER'),('    return MermaidRenderWidget(mermaidCode: code);','EXPERIMENT_MERMAID_WIDGET')]:
  assert s.count(needle)==1
  indent=needle[:len(needle)-len(needle.lstrip())]
  s=s.replace(needle,indent+"debugPrint('"+label+"');\n"+needle)
 pathlib.Path(f'lib/widgets/history_555_{variant}.dart').write_text(s)
