#!/bin/sh
set -eu
BUNDLE_ROOT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
export BUNDLE_ROOT
exec python3 - "$@" <<'PY'
import subprocess,json,sys,os,selectors,time,re,signal,unicodedata
mode=sys.argv[1] if len(sys.argv)>1 else '--smoke'
p=subprocess.Popen([os.environ['BUNDLE_ROOT']+'/bin/cua-mcp'],stdin=subprocess.PIPE,stdout=subprocess.PIPE,stderr=subprocess.PIPE,start_new_session=True)
sel=selectors.DefaultSelector()
sel.register(p.stdout,selectors.EVENT_READ,'out');sel.register(p.stderr,selectors.EVENT_READ,'err')
buffers={'out':b'','err':b''};seq=0
stage='initialize'
def request(method,params):
 global seq
 seq+=1; ident=seq
 p.stdin.write((json.dumps({'jsonrpc':'2.0','id':ident,'method':method,'params':params})+'\n').encode());p.stdin.flush()
 deadline=time.monotonic()+100
 while time.monotonic()<deadline:
  for key,_ in sel.select(1):
   chunk=os.read(key.fileobj.fileno(),65536)
   if not chunk:
    sel.unregister(key.fileobj)
    if key.data=='out': raise RuntimeError('server closed stdout: '+buffers['err'].decode(errors='replace')[-2000:])
    continue
   buffers[key.data]+=chunk
   if key.data!='out':continue
   while b'\n' in buffers['out']:
    line,buffers['out']=buffers['out'].split(b'\n',1)
    msg=json.loads(line)
    if msg.get('method')=='elicitation/create':
     meta=msg.get('params',{}).get('_meta',{})
     allowed=(meta.get('connector_id')=='computer-use' and meta.get('tool_name') in {'get_app_state','press_key','click'} and meta.get('tool_params',{}).get('app')=='com.apple.calculator' and meta.get('riskLevel')=='low')
     reply={'jsonrpc':'2.0','id':msg['id'],'result':{'action':'accept' if allowed else 'decline','content':{}}}
     p.stdin.write((json.dumps(reply)+'\n').encode());p.stdin.flush()
     if not allowed:raise RuntimeError('unexpected approval request declined: '+str(meta.get('tool_name')))
     continue
    if msg.get('id')!=ident:continue
    if 'error' in msg: raise RuntimeError(json.dumps(msg['error']))
    result=msg['result']
    if result.get('isError'): raise RuntimeError(next((c.get('text','') for c in result.get('content',[]) if c.get('type')=='text'),'tool error'))
    return result
 raise RuntimeError('timed out: '+buffers['err'].decode(errors='replace')[-2000:])
def js(code):return request('tools/call',{'name':'js','arguments':{'code':code,'title':'Verifying local Computer Use','timeout_ms':60000}})
def texts(result):return '\n'.join(c.get('text','') for c in result.get('content',[]) if c.get('type')=='text')
try:
 result=request('initialize',{'protocolVersion':'2025-11-25','capabilities':{'elicitation':{'form':{}}},'clientInfo':{'name':'cua-bundle-smoke','version':'1.0'}})
 assert 'serverInfo' in result
 p.stdin.write(b'{"jsonrpc":"2.0","method":"notifications/initialized"}\n');p.stdin.flush()
 print('PASS initialize',flush=True)
 stage='tools/list'
 listed=request('tools/list',{})['tools'];names={x['name'] for x in listed}
 assert {'js','js_reset'}<=names,names
 print('PASS tools/list: '+', '.join(sorted(names)),flush=True)
 desc=next(x['description'] for x in listed if x['name']=='js')
 if 'exactly one' in desc and 'cua.getApp' in desc:print('PASS first-call rule advertised by server',flush=True)
 else:print('WARN Codex tool descriptions not found: agents get less guidance. Enable Computer Use in the Codex app.',flush=True)
 if mode=='--handshake':sys.exit(0)
 stage='first-call / open Calculator'
 result=js('let app = await cua.getApp("com.apple.calculator");')
 print(texts(result) if mode=='--inspect-app' else 'PASS first-call / open Calculator',flush=True)
 if mode=='--inspect-app':sys.exit(0)
 stage='Calculator clear'
 # Clear twice: Clear removes the entry; the subsequent All Clear removes a pending expression.
 for _ in range(2):
  match=re.search(r'(?m)^\s*(\d+) button (?:Description: All Clear\b|Clear\b)',texts(result))
  assert match,'Calculator Clear/All Clear button absent'
  result=js('await app.click('+match.group(1)+'); await app.getAXState({ disableDiffing: true });')
 print('PASS Calculator cleared',flush=True)
 stage='Calculator input'
 result=js('await app.pressKey("1"); await app.pressKey("7"); await app.pressKey("asterisk"); await app.pressKey("2"); await app.pressKey("3"); await app.pressKey("Return"); await app.getAXState();')
 output=texts(result)
 print(output,flush=True)
 # The runtime may answer with a diff line ("~ 4 text \u2066391\u2069") instead of
 # "Value: 391". Strip invisible direction marks and accept either shape.
 clean=''.join(ch for ch in output if unicodedata.category(ch)!='Cf')
 assert re.search(r'(?m)^.*\b(?:text|Value:|value:)\b.*\b391\b',clean),'391 absent from screen accessibility state'

 print('PASS Calculator screen reads 391',flush=True)
 stage='Calculator screenshot'
 result=js('await app.getScreenshot();')
 assert any(x.get('type')=='image' for x in result.get('content',[])),'no screenshot returned'
 print('PASS Calculator screenshot',flush=True)
 stage='quit Calculator'
 js('await app.pressKey("super+q");')
 deadline=time.monotonic()+5
 while True:
  running=subprocess.run(['pgrep','-x','Calculator'],stdout=subprocess.DEVNULL,stderr=subprocess.PIPE)
  if running.returncode==1:break
  if running.returncode!=0:raise RuntimeError('could not verify Calculator process exit')
  if time.monotonic()>=deadline:raise RuntimeError('Calculator is still running')
  time.sleep(0.1)
 print('PASS quit Calculator',flush=True)
 stage='reset'
 request('tools/call',{'name':'js_reset','arguments':{}})
 print('PASS js_reset',flush=True)
except Exception as e:
 print('FAIL '+stage+': '+(str(e) or e.__class__.__name__),flush=True)
 stages=['initialize','tools/list','first-call / open Calculator','Calculator clear','Calculator input','Calculator screenshot','quit Calculator','reset']
 if stage in stages:
  for blocked in stages[stages.index(stage)+1:]: print('FAIL '+blocked+': blocked by previous failure',flush=True)
 sys.exit(1)
finally:
 try:p.stdin.close()
 except BrokenPipeError:pass
 try:p.wait(timeout=3)
 except subprocess.TimeoutExpired:
  os.killpg(p.pid,signal.SIGTERM)
  try:p.wait(timeout=3)
  except subprocess.TimeoutExpired:os.killpg(p.pid,signal.SIGKILL);p.wait()
PY
