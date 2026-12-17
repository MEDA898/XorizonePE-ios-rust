import math,struct,zlib,json
from pathlib import Path
out=Path('Assets.xcassets/AppIcon.appiconset')
out.mkdir(parents=True,exist_ok=True)
def chunk(k,b):
    return struct.pack('>I',len(b))+k+b+struct.pack('>I',zlib.crc32(k+b))
def pixel(x,y):
    a=abs(x)
    if a<310 and abs(y)<360-a*.55:
        if y< -38-a*.55: return (113,255,190)
        if y> a*.55 and a>14:return (46,204,113) if x<0 else (16,163,111)
    for c,s in [(0,1),(.866,.5),(.866,-.5)]:
        u,v=abs(c*x+s*y),abs(c*y-s*x)
        if u<125 and (v<10 or (v<44 and abs(u-v-65)<12)):return (244,255,253)
    g=int(44*math.exp(-(x*x+y*y)/190000))
    return (5,26+g,29+g//2)
raw=b''.join(b'\0'+b''.join(bytes(pixel(x,y)) for x in range(-512,512)) for y in range(-512,512))
(out/'Icon.png').write_bytes(b'\x89PNG\r\n\x1a\n'+chunk(b'IHDR',struct.pack('>IIBBBBB',1024,1024,8,2,0,0,0))+chunk(b'IDAT',zlib.compress(raw))+chunk(b'IEND',b''))
(out/'Contents.json').write_text(json.dumps(dict(images=[dict(filename='Icon.png',idiom='universal',platform='ios',size='1024x1024')],info=dict(author='xcode',version=1))))
