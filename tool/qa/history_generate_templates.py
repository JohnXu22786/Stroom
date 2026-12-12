#!/usr/bin/env python3
import pathlib,subprocess
for fix,before,after in [('886','a0b090ad','315275e0'),('1111','6189eb61','3e1fcfbd')]:
 for variant,rev in [('before',before),('after',after)]:
  s=subprocess.check_output(['git','show',rev+':assets/vendor/mermaid_render.html'],text=True)
  needle="var code = params.get('code');"
  assert s.count(needle)==1
  s=s.replace(needle,"var code = 'graph TD\\nA[Start] --> B[Done]';")
  if fix=='886':
   needle='    function loadLibrary() {'
   assert s.count(needle)==1
   s=s.replace(needle,needle+"\n      console.log('EXPERIMENT_PENDING_LIBRARY'); return new Promise(function() {});",1)
  else:
   needle='    function loadLibrary() {' if variant=='before' else '    function loadLibrary(skipCache) {'
   assert s.count(needle)==1
   override="""    var experimentOriginalObjectURL = URL.createObjectURL.bind(URL);
    var experimentFirstObjectURL = true;
    URL.createObjectURL = function(blob) {
      if (experimentFirstObjectURL) { experimentFirstObjectURL = false; console.log('EXPERIMENT_BAD_CACHE_URL'); return 'invalid-mermaid-cache://broken'; }
      return experimentOriginalObjectURL(blob);
    };
"""
   val='new Blob([Uint8Array.from(atob("EXPERIMENT_BASE64"), function(c) { return c.charCodeAt(0); })], {type: "text/javascript"})'
   inject="\n      console.log('EXPERIMENT_INJECTED_CACHE'); return Promise.resolve("+(val if variant=='before' else '{blob: '+val+', cached: !skipCache}')+");"
   s=s.replace(needle,override+needle+inject,1)
  pathlib.Path(f'assets/vendor/history_{fix}_{variant}.html').write_text(s)
