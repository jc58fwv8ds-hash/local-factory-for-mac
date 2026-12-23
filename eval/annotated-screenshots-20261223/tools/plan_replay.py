"""Sends past planning requests again, with the old and with the new wording, and prints which files each plan names.
usage: replay.py <out.jsonl> <old|new|…> [case …]"""
import json,os,re,sys,urllib.request,time
P=os.path.expanduser('~/Library/Application Support/Harness/model-calls/')
def past(stamp):
    for l in open(P+stamp[:10]+'.jsonl',encoding='utf8'):
        if stamp in l and '安全な成果物計画アシスタント' in l:
            d=json.loads(l)
            if d['time'].startswith(stamp):
                m=d['messages']; return json.loads(m) if isinstance(m,str) else m
    raise SystemExit('none at '+stamp)
CASES={'n1 形':'2026-12-23T12:38','n2 色':'2026-12-23T12:52','n3 配置':'2026-12-23T13:07','題名・追加':'2026-12-23T11:13','題名・一覧':'2026-12-23T11:33',
 '新規2':'2026-12-23T07:44','新規4':'2026-12-23T08:41','削除':'2026-12-23T09:05','iPhone一覧':'2026-12-12T14:09','添付':'2026-12-12T14:25'}
# Requests of several files on the same app, made up for this comparison.
NEW={'写真':'植物に写真を1枚付けられるようにして。一覧にも小さく出して。','履歴':'「水をあげた」の履歴を植物ごとに見られる画面を足して。','通知':'水やりの日の朝に通知を出して。時刻は設定画面で選べるようにして。',
 '並び':'一覧を名前の順でも並べられるようにして。','空':'植物が1つもないときに、追加のしかたを一覧に出して。'}
def request(name):
    if name in CASES: return past(CASES[name])
    m=past('2026-12-23T09:05'); u=m[-1]['content']
    m[-1]['content']=u.replace('植物を一覧から削除できるようにして。削除の前に確認を出して。',NEW[name],1); assert m[-1]['content']!=u
    return m
OLD='ユーザーの目的を、2〜8ファイルの計画へ分解してください。'
WORD={'old':OLD,
 'new':'ユーザーの目的を果たすのに要るファイルだけを、1〜8ファイルの計画にしてください。1つのファイルで済む変更は、1ファイルだけの計画にします。\n'
       '頼まれていない見た目や動きの変更と、「念のため」「必要なら」と確かめるだけのファイルは入れないでください。',
 'small':'ユーザーの目的を、1〜8ファイルの計画へ分解してください。文字・色・形・位置だけの小さな直しのように、1つのファイルを書き換えるだけで\n'
         '画面まで変わるものは1ファイルだけにし、ほかのファイルを足さないでください。画面の部品、データ、呼び出す側のどれかが増えるものは、つながるまでの全ファイルを入れてください。',
 'plain':'ユーザーの目的を、1〜8ファイルの計画へ分解してください。'}
def ask(messages,least):
    st={'type':'string'}
    schema={'type':'object','properties':{'files':{'type':'array','items':{'type':'object','properties':{'path':st,'instruction':st},'required':['path','instruction'],'additionalProperties':False},'minItems':least,'maxItems':8}},'required':['files'],'additionalProperties':False}
    body={'model':'qwen4-rem5','messages':messages,'temperature':0,'stream':False,'max_tokens':4096,'chat_template_kwargs':{'enable_thinking':False},
          'response_format':{'type':'json_schema','json_schema':{'name':'harness_response','strict':True,'schema':schema}}}
    r=urllib.request.urlopen(urllib.request.Request('http://127.0.0.1:8088/v1/chat/completions',json.dumps(body).encode(),{'Content-Type':'application/json'}),timeout=600)
    return json.load(r)['choices'][0]['message']['content']
out,which=sys.argv[1:3]; names=sys.argv[3:] or list(CASES)+list(NEW)
for n in names:
    m=request(n); s=m[0]['content']; assert OLD in s
    m[0]['content']=s.replace(OLD,WORD[which]); t=time.time()
    a=ask(m,2 if which=='old' else 1)
    try: f=[(x['path'],x['instruction']) for x in json.loads(a)['files']]
    except Exception as e: f=[('?',str(e))]
    open(out,'a').write(json.dumps({'case':n,'which':which,'files':f},ensure_ascii=False)+'\n')
    print(which,n,round(time.time()-t),len(f),[p.split('/')[-1] for p,_ in f],flush=True)
