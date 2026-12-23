"""The comparison tried on pictures whose right answer is known."""
import subprocess, sys, json
from PIL import Image, ImageDraw
import os
W=os.path.dirname(os.path.abspath(__file__)); O=W+'/../accept/op/a4/'; T=W+'/try'; os.makedirs(T,exist_ok=True)
src=Image.open(O+'06-two.png').convert('RGB'); tree=O+'06-two.txt'
boxes=[(250.3,225.3,354.0,259.6),(250.3,348.0,354.0,382.3)]; tg=['248,223,356,262','248,346,356,385']
def button(d,b,r,fill=(0,136,255)): d.rounded_rectangle([round(v*3) for v in b],radius=r*3,fill=fill)
def case(name,edit,treeEdit=None,extra=()):
    im=src.copy(); edit(ImageDraw.Draw(im)); p=f'{T}/{name}.png'; im.save(p); t=tree
    if treeEdit: t=f'{T}/{name}.txt'; open(t,'w').write(treeEdit(open(tree).read()))
    out=subprocess.run([sys.executable,W+'/compare.py',O+'06-two.png',p,tree,t,f'{T}/{name}-cmp.png','--target',*tg,'--button','水をあげた','--fill','200,195','200,600'],capture_output=True,text=True)
    if out.returncode: print(name,out.stderr[-600:]); return
    r=json.loads(out.stdout); print(name,'|',r['変わった画素'],'| 外の要素',r['対象の外の要素の変化'],'|',[x['corner'] for x in r['ボタン「水をあげた」']['後']],'|',{k:v for k,v in r.items() if k.startswith('色')})
case('same',lambda d:None)
case('square-both',lambda d:[ (d.rectangle([round(v*3) for v in b],fill=(245,245,245)),button(d,b,6)) for b in boxes])
case('square-one',lambda d:(d.rectangle([round(v*3) for v in boxes[0]],fill=(245,245,245)),button(d,boxes[0],6)))
case('radius-14',lambda d:[ (d.rectangle([round(v*3) for v in b],fill=(245,245,245)),button(d,b,14)) for b in boxes])
case('plus-instead',lambda d:d.rounded_rectangle([341*3,61*3,387*3,107*3],radius=20,fill=(250,250,252),outline=(180,180,190)))
case('page-colour',lambda d:d.rectangle([0,500*3,1206,2622],fill=(255,255,255)))
case('title-moved',lambda d:None,lambda t:t.replace('{{16.0, 119.7}, {191.0, 40.7}}','{{16.0, 125.7}, {191.0, 40.7}}'))
case('title-gone',lambda d:None,lambda t:t.replace("label: 'モンステラ'","label: 'モンス'"))
def recolour(d):
    im=d._image; px=im.load()
    for y in range(int(199*3),int(219.3*3)):
        for x in range(int(296*3),int(354*3)):
            r,g,b=px[x,y]
            if g-r>20: px[x,y]=(r,b,g)
case('days-text-blue',recolour)
case('card-white',lambda d:[d.rounded_rectangle([32*3,y*3,370*3,(y+92)*3],radius=48,fill=(255,255,255)) for y in (183,306)])
