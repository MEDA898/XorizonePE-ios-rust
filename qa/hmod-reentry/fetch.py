"""Public historical package bytes, explicitly pinned. Reject changed remote registry snapshots; never trust a replay over revocation or expiry."""
from pathlib import Path
import urllib.parse,urllib.request,hashlib,sys,zipfile,os
def safe(url):
 p=urllib.parse.urlsplit(url)
 if p.scheme!='https' or p.username or p.password or p.port not in (443,None) or p.hostname not in {'github.com','objects.githubusercontent.com','release-assets.githubusercontent.com','dl.playhorizon.dev'}:raise ValueError('unapproved public fixture transport')
class Redirect(urllib.request.HTTPRedirectHandler):
 def redirect_request(self,req,fp,code,msg,headers,newurl):safe(newurl);return super().redirect_request(req,fp,code,msg,headers,newurl)
open_=urllib.request.build_opener(urllib.request.ProxyHandler({}),Redirect())
w=Path(sys.argv[1]);w.mkdir(exist_ok=False);dom='https://dl.playhorizon.dev/';rel='https://github.com/horizon-rust/horizon-mods/releases/download/';obj='a4e606d4991edda1d28bfd34f5820df20aa047b97455be54eca5f088ff5de73f'
files=[('registry.json',dom+'dist/registry.json',542,'9d74b2ed31622a4bee007976c39c8ed69a6e9eb96b94f904a0cd7c84357b5676'),('releases.json',dom+'dist/releases.json',38342,'201bf8854f8cadf1a1d1600de5d5f1daa81f371c9f17df5ebcf2b9803509a099'),(obj,dom+'mods/objects/'+obj,6434420,obj),('jei.hmod',rel+'jei_horizon-0.4.9/jei_horizon-0.4.9.hmod',3866586,'30e9d7532e99ca50617d391f623fb956cc17bcabd3e4d0fdce14eedcd81e309f'),('jade-0.1.4.hmod',rel+'jade_horizon-0.1.4/jade_horizon-0.1.4.hmod',3394322,'d6b2738f4410564941aff263f8f552b2fa22805f3bb45051a0bb5a5da84520ad'),('waila-0.1.1.hmod',rel+'gearbox_waila-0.1.1/gearbox_waila-0.1.1.hmod',3210168,'53b5b8fe0e52a6f57b424a4178cd8560ecc28eed7decd149b75403c3730774ad')]
for name,url,n,digest in files:
 safe(url);req=urllib.request.Request(url,headers={'Accept-Encoding':'identity','User-Agent':'Horizon-PE-verified-native-QA/1'})
 try:
  with open_.open(req,timeout=60)as resp:
   if resp.status!=200 or resp.headers.get('Content-Encoding','identity')!='identity':raise ValueError('unexpected transport')
   raw=resp.read(n+1)
 except Exception:raise SystemExit('PUBLIC_FIXTURE_UNAVAILABLE '+name) from None
 if len(raw)!=n or hashlib.sha256(raw).hexdigest()!=digest:raise SystemExit('PUBLIC_FIXTURE_CHANGED stop, fresh review required: '+name)
 p=w/name;p.write_bytes(raw);p.chmod(0o400)
 if name.endswith('.hmod'):
  with zipfile.ZipFile(p)as z:
   bad={'.mp3','.aac','.ogg','.oga','.opus','.mid','.midi','.m4a','.wav','.flac','.mp4','.webm','.mov'}
   if any(Path(x).suffix.lower() in bad for x in z.namelist()):raise SystemExit('unexpected media member in approved original')
 print('VERIFIED_PUBLIC_FIXTURE',name,n,digest)
w.chmod(0o500)
