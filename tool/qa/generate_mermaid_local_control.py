from pathlib import Path
import base64
src = Path('tool/qa/mermaid_initial_widget.dart').read_text()
js = base64.b64encode(Path('assets/vendor/mermaid.min.js').read_bytes()).decode('ascii')
old = '<script src="https://cdn.jsdelivr.net/npm/mermaid@11/dist/mermaid.min.js">\n  </script>'
new = "<script>var raw=atob('" + js + "');var buf=new Uint8Array(raw.length);for(var i=0;i<raw.length;i++)buf[i]=raw.charCodeAt(i);var script=document.createElement('script');script.textContent=new TextDecoder().decode(buf);document.head.appendChild(script);</script>"
assert src.count(old) == 1
Path('tool/qa/mermaid_initial_local_widget.dart').write_text(src.replace(old,new))
print('Only the script loader tag was replaced; bundle bytes:',len(js))
