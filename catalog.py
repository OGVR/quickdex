import json, os, re, sys, urllib.request, urllib.parse, subprocess
from pathlib import PurePosixPath

UA={'User-Agent':'Quickdex/1.0','Accept':'application/vnd.github+json'}
def get(url):
    req=urllib.request.Request(url,headers=UA)
    with urllib.request.urlopen(req,timeout=20) as response: return response.read()
def valid(source, skill):
    return bool(re.fullmatch(r'[A-Za-z0-9-]+/[A-Za-z0-9_.-]+',source) and re.fullmatch(r'[A-Za-z0-9_.-]+',skill))
def clean(source,skill,name,count):
    if not valid(source,skill): return None
    return {'source':source,'skill':skill,'name':str(name),'installs':int(count)}
def repo_info(source):
    return json.loads(get('https://api.github.com/repos/'+source))
def resolve(source,skill):
    info=repo_info(source); branch=info['default_branch']
    if source=='openai/skills':
        path='skills/.curated/'+skill
    else:
        url='https://api.github.com/repos/'+source+'/git/trees/'+urllib.parse.quote(branch,safe='')+'?recursive=1'
        tree=json.loads(get(url))
        match=[]
        norm=lambda s: re.sub(r'[^a-z0-9]','',s.lower())
        for item in tree.get('tree',[]):
            name=item.get('path','')
            if not name.endswith('/SKILL.md') and name!='SKILL.md': continue
            parent=str(PurePosixPath(name).parent)
            if norm(PurePosixPath(parent).name)==norm(skill): match.append(parent)
        roots=[x.get('path') for x in tree.get('tree',[]) if x.get('path')=='SKILL.md']
        if not match:
            files=[x.get('path','') for x in tree.get('tree',[]) if x.get('path','').endswith('/SKILL.md') or x.get('path')=='SKILL.md']
            if len(files) <= 80:
                from concurrent.futures import ThreadPoolExecutor
                def check(file):
                    try:
                        u='https://raw.githubusercontent.com/'+source+'/'+urllib.parse.quote(branch,safe='')+'/'+urllib.parse.quote(file,safe='/')
                        content=get(u).decode('utf-8',errors='replace')
                        for line in content.splitlines()[:25]:
                            if line.startswith('name:') and norm(line[5:].strip().strip('\"\''))==norm(skill): return str(PurePosixPath(file).parent)
                    except Exception: pass
                    return None
                with ThreadPoolExecutor(max_workers=8) as pool: match=[p for p in pool.map(check,files) if p is not None]
        if not match and roots: match=['.']
        if len(match)!=1:
            raise ValueError('이 스킬의 정확한 위치를 찾지 못했어요. 상세 보기에서 설치 방법을 확인해 주세요.')
        path=match[0]
    rawpath='SKILL.md' if path=='.' else path+'/SKILL.md'
    url='https://raw.githubusercontent.com/'+source+'/'+urllib.parse.quote(branch,safe='')+'/'+urllib.parse.quote(rawpath,safe='/')
    text=get(url).decode('utf-8',errors='replace')
    description=''
    for line in text.splitlines()[:40]:
        if line.startswith('description:'):
            description=line[len('description:'):].strip().strip('\"\''); break
    return {'source':source,'skill':skill,'path':path,'branch':branch,'stars':info.get('stargazers_count',0),'description':description,'repoDescription':info.get('description') or ''}
try:
    mode=sys.argv[1]
    if mode=='popular':
        html=get('https://www.skills.sh/').decode('utf-8',errors='replace').replace('\\"','"')
        pattern=r'\{"source":"([^"\\]+)","skillId":"([^"\\]+)","name":"([^"\\]+)","installs":(\d+)'
        items=[]; seen=set()
        for source,skill,name,count in re.findall(pattern,html):
            row=clean(source,skill,name,count)
            if row and (source,skill) not in seen:
                seen.add((source,skill));items.append(row)
            if len(items)>=100: break
        if not items: raise ValueError('인기 목록의 형식이 바뀌었어요. 잠시 후 다시 시도해 주세요.')
        result={'items':items}
    elif mode=='search':
        q=sys.argv[2].strip()
        if len(q)<2: raise ValueError('검색어를 두 글자 이상 입력해 주세요.')
        data=json.loads(get('https://skills.sh/api/search?'+urllib.parse.urlencode({'q':q,'limit':100})))
        rows=[clean(x.get('source',''),x.get('skillId',''),x.get('name',''),x.get('installs',0)) for x in data.get('skills',[])]
        result={'items':sorted([r for r in rows if r],key=lambda r:r['installs'],reverse=True)}
    elif mode in ('detail','install'):
        source,skill=sys.argv[2:4]
        if not valid(source,skill): raise ValueError('올바르지 않은 스킬 정보입니다.')
        info=resolve(source,skill)
        if mode=='install':
            helper=os.path.join(os.path.dirname(__file__),'SkillTools','install-skill-from-github.py')
            proc=subprocess.run([sys.executable,helper,'--repo',source,'--path',info['path']],text=True,capture_output=True,timeout=120)
            if proc.returncode: raise ValueError((proc.stderr or proc.stdout or '설치하지 못했어요.')[-1200:])
            info['installed']=True
        result=info
    else: raise ValueError('지원하지 않는 요청입니다.')
    print(json.dumps(result,ensure_ascii=False))
except Exception as exc:
    print(json.dumps({'error':str(exc)},ensure_ascii=False));sys.exit(1)
