from pathlib import Path
import base64,hashlib
src = Path('tool/qa/mermaid_initial_widget.dart').read_text()
url = 'https://cdn.jsdelivr.net/npm/mermaid@11.16.1/dist/mermaid.min.js'
old = '<script src="https://cdn.jsdelivr.net/npm/mermaid@11/dist/mermaid.min.js">\n  </script>'
assert src.count(old) == 1
js = Path('/tmp/mermaid-pinned-cdn.js').read_bytes()
print('PINNED_CDN_SHA256=' + hashlib.sha256(js).hexdigest())
encoded = base64.b64encode(js).decode('ascii')
local = "<script>var raw=atob('" + encoded + "');var buf=new Uint8Array(raw.length);for(var i=0;i<raw.length;i++)buf[i]=raw.charCodeAt(i);var script=document.createElement('script');script.textContent=new TextDecoder().decode(buf);document.head.appendChild(script);</script>"
remote = '<script src="' + url + '">\n  </script>'
Path('tool/qa/mermaid_identical_network_widget.dart').write_text(src.replace(old, remote))
Path('tool/qa/mermaid_identical_local_widget.dart').write_text(src.replace(old, local))
