#!/usr/bin/env python3
"""Build66 exact overlay and presentation-contract check. No network."""
from pathlib import Path
import argparse, hashlib,json,plistlib,re,subprocess
root=Path(__file__).resolve().parents[1]
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def text(p):return (root/p).read_text()
def require(c,m):assert c,m
parser=argparse.ArgumentParser();parser.add_argument('mode', choices=['before','after']);a=parser.parse_args()
m=json.loads(text('scripts/launcher-localization66-manifest.json'));patch=root/'patches/hpe-build66-launcher-localization.patch'
require(m['schema']==1 and sha(patch)==m['patch_sha256'],'exact localization patch changed')
require(len(m['before'])==len(m['after'])==45 and set(m['before'])==set(m['after']),'localization file set changed')
for rel,digest in m[a.mode].items():
    p=root/rel
    require(not p.is_symlink() and (not p.exists() if digest is None else p.is_file() and sha(p)==digest),'localized pre/post identity drift '+rel)
if a.mode=='after':
    d=root/'ios/Localization';require({p.name for p in d.iterdir() if p.is_dir()}=={'en.lproj','ru.lproj'},'only RU+EN language assets expected')
    en=json.loads((d/'en.lproj/HPEInterface.json').read_text());ru=json.loads((d/'ru.lproj/HPEInterface.json').read_text())
    require(len(en)==1623 and ru=={},'RU+EN dictionary size or original Russian changed')
    for k,v in en.items():
        require(isinstance(v,str) and bool(v),'empty or invalid EN entry '+k)
        require(sorted(re.findall(r'\{\d+\}',k))==sorted(re.findall(r'\{\d+\}',v)),'placeholder mismatch '+k)
    require(en['Играть']=='Play','Play key')
    plist=plistlib.loads((root/'ios/Info.plist').read_bytes())
    require(plist['CFBundleDevelopmentRegion']=='en' and plist['CFBundleLocalizations']==['en','ru'],'preferred locale/fallback')
    require(plist['CFBundleShortVersionString']=='0.24.38' and plist['CADisableMinimumFrameDurationOnPhone'] is True,'release identity/ProMotion drift')
    # Both original mode controls remain disabled; translation is presentation only.
    menu=text('ios/HPEBedrockSettingsSection.swift')
    for label in ('Войти через Microsoft/Xbox','Подключиться'):
        require(re.search(r'Button \{\} label: \{ Label\(HPELocalize\.text\("'+label+r'"\).*?\}\s*\.buttonStyle\(.bordered\).controlSize\(.large\).disabled\(true\)',menu,re.S) is not None,'disabled Bedrock action altered '+label)
    # User content is explicitly passed through verbatim, not localized.
    for f,needles in {'LauncherChatPanel.swift':['Text(verbatim: message.body)','Text(verbatim:pending)'],'LauncherChatSocial.swift':['Text(verbatim:post.body)'],'LauncherChatDMReports.swift':['Text(verbatim:message.body)','Text(verbatim:item.body)','Text(verbatim:reason)'],'LauncherChatModeration.swift':['Text(verbatim:player.nickname)','Text(verbatim:message.nickname)','Text(verbatim:message.body)'],'LauncherChatPlayerCard.swift':['Text(verbatim:bio)']}.items():
        s=text('ios/'+f).replace(' ','')
        for n in needles:require(n.replace(' ','') in s,'verbatim chat/identity regression '+f)
    policy=text('ios/ReleasePolicyCore.swift')
    require('policy.valid(version: manifest.version, postURL: url)' in policy and 'values.count == changes.count' in policy,'policy authorization/translation extension missing')
    pack=text('scripts/package.sh')
    require('for language in en ru;' in pack and 'cp "ios/Localization/$language.lproj/"*' in pack and 'swift_sources=(ios/*.swift)' in pack,'actual packaging language resources')
    require(subprocess.run(['bash','-n',str(root/'scripts/package.sh')],check=False).returncode==0,'package shell syntax')
print('HPE_LOCALIZATION66_EXACT_'+a.mode.upper()+' PASS')
