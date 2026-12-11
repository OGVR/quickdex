import json, os, select, shutil, subprocess, sys, time
p = subprocess.Popen([os.environ.get('QUICKDEX_CODEX') or shutil.which('codex') or 'codex', 'app-server'], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True, bufsize=1)
def send(msg):
    p.stdin.write(json.dumps(msg)+'\n'); p.stdin.flush()
def request(i, method, params):
    send({'id':i,'method':method,'params':params})
    until=time.monotonic()+25
    while time.monotonic()<until:
        if not select.select([p.stdout],[],[],1)[0]: continue
        line=p.stdout.readline()
        if not line: break
        data=json.loads(line)
        if data.get('id') == i:
            if 'error' in data: raise RuntimeError(data['error'].get('message','요청 실패'))
            return data.get('result',{})
    raise RuntimeError('서버 응답 시간이 초과되었습니다.')
try:
    request(1,'initialize',{'clientInfo':{'name':'quickdex','version':'1.0'},'capabilities':{'experimentalApi':True}})
    send({'method':'initialized','params':{}})
    result=request(2,'accountSession/list',{'refreshWorkspaceMetadata':True})
    active=result.get('activeSessionId')
    session=next((x for x in result.get('sessions',[]) if x.get('sessionId')==active),None)
    if not session: raise RuntimeError('현재 로그인된 ChatGPT 계정을 찾을 수 없습니다.')
    items=[{'id':w['accountId'],'name':w.get('name') or w.get('kind') or '작업 공간','kind':w.get('kind','')} for w in session.get('workspaces',[])]
    if len(sys.argv)>1 and sys.argv[1]=='switch':
        target=sys.argv[2]
        if target not in [w['id'] for w in items]: raise RuntimeError('선택한 작업 공간에 접근할 수 없습니다.')
        request(3,'accountSession/switch',{'sessionId':active,'accountId':target,'allowBrowserLogin':False})
        print(json.dumps({'ok':True},ensure_ascii=False))
    else:
        print(json.dumps({'items':items,'selected':session.get('selectedWorkspaceAccountId')},ensure_ascii=False))
except Exception as e:
    print(json.dumps({'error':str(e)},ensure_ascii=False))
    sys.exit(1)
finally:
    p.terminate()
