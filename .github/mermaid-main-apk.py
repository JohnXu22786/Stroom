import base64, os, re, subprocess, sys, time, xml.etree.ElementTree as ET
from pathlib import Path
out=Path(sys.argv[1]); pkg='com.johntsui.stroom'
def adb(*args): return subprocess.run(['adb',*args],capture_output=True,text=True).stdout
def dump():
    adb('shell','uiautomator','dump','/sdcard/window.xml')
    x=adb('shell','cat','/sdcard/window.xml')
    try: return ET.fromstring(x),x
    except ET.ParseError: return None,x
def find(label):
    root,xml=dump()
    if root is None: return None
    for node in root.iter('node'):
        if label.lower() in (node.get('content-desc','')+' '+node.get('text','')).lower():
            bounds=node.get('bounds',''); m=re.findall(r'\d+',bounds)
            if len(m)==4: return ((int(m[0])+int(m[2]))//2,(int(m[1])+int(m[3]))//2)
    return None
def tap_label(label):
    pos=find(label)
    print('FIND',label,pos,flush=True)
    if pos: adb('shell','input','tap',*map(str,pos)); time.sleep(2); return True
    return False
def snapshot(name):
    root,xml=dump(); (out/(name+'.xml')).write_text(xml)
    with (out/(name+'.png')).open('wb') as f: subprocess.run(['adb','exec-out','screencap','-p'],stdout=f)
    (out/(name+'.log')).write_text(adb('logcat','-d','-v','threadtime'))
    print('XML',name,xml,flush=True)
    print('IMAGE_START',name,flush=True)
    b=base64.b64encode((out/(name+'.png')).read_bytes()).decode()
    for i in range(0,len(b),1024): print(b[i:i+1024])
    print('IMAGE_END',name,flush=True)
    print('LOG',name,'\n'.join(x for x in (out/(name+'.log')).read_text().splitlines() if any(w in x.lower() for w in ('mermaid','chromium','fatal exception')))[-5000:],flush=True)
def start():
    adb('shell','am','force-stop',pkg); adb('logcat','-c'); adb('shell','monkey','-p',pkg,'1'); time.sleep(15)
    if tap_label('Restart now'):
        time.sleep(8); adb('shell','monkey','-p',pkg,'1'); time.sleep(15)
    tap_label('Remind me later')
    for i in range(6):
        if tap_label('Chart maker'): return True
        adb('shell','input','swipe','160','535','160','180','450');time.sleep(2)
    return False
print('WEBVIEW',adb('shell','dumpsys','webviewupdate'),flush=True)
print('PACKAGE',adb('shell','dumpsys','package',pkg)[:10000],flush=True)
for network in ('online',):
    adb('shell','svc','wifi','enable' if network=='online' else 'disable')
    adb('shell','svc','data','enable' if network=='online' else 'disable'); time.sleep(5)
    print('NETWORK',network,adb('shell','dumpsys','connectivity')[:12000],flush=True)
    for repeat in range(1,4):
        for typ,label in [('flowchart','Flowchart'),('sequence','Sequence diagram'),('class','Class diagram'),('state','State diagram'),('er','ER diagram')]:
            name=f'{network}-{typ}-{repeat}'
            if not start(): snapshot(name+'-navigation-failed'); continue
            if typ!='flowchart':
                if not tap_label(label):
                    adb('shell','input','swipe','290','100','30','100','400');time.sleep(1)
                    if not tap_label(label): snapshot(name+'-selection-failed');continue
            time.sleep(20);snapshot(name)
