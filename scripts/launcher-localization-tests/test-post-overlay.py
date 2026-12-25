#!/usr/bin/env python3
"""Verify post-overlay source/resources without depending on old RU literal assertions.
Usage: python3 test-post-overlay.py /actual/checkout [--ipa /path/file.ipa]
"""
import argparse, pathlib, hashlib, plistlib, json, re, zipfile
p=argparse.ArgumentParser();p.add_argument('checkout',type=pathlib.Path);p.add_argument('--ipa',type=pathlib.Path);args=p.parse_args();root=args.checkout.resolve();ios=root/'ios';n=0

def check(value,why):
 global n
 if not value: raise AssertionError(why)
 n+=1

def digest(data): return hashlib.sha256(data).hexdigest()

def sha_file(path,expected):check(digest(path.read_bytes())==expected,f'Unexpected digest: {path.name}')

resources={
 'en.lproj/HPEInterface.json':'1cf5e2137e2a4919ab7bf9a231adbe7318b26c868bc46df6e3a9e07cbb1cabfe',
 'en.lproj/InfoPlist.strings':'73e2d15ae2ef080d7480c8bc1a289cf1fc4c023a1022c660ee3064e3835b1269',
 'ru.lproj/HPEInterface.json':'ca3d163bab055381827226140568f3bef7eaac187cebd76878e0b63e9e442356',
 'ru.lproj/InfoPlist.strings':'c913672160c682621db91f1bdf508df3049ad1f44cb260c51891fc0b1b089328',
}
local=ios/'Localization';actual={str(f.relative_to(local)) for f in local.rglob('*') if f.is_file()};check(actual==set(resources),'exact RU/EN resources tree')
for name,sha in resources.items():sha_file(local/name,sha)
T=json.loads((local/'en.lproj/HPEInterface.json').read_text());check(len(T)==1623,'exact EN key count');check(json.loads((local/'ru.lproj/HPEInterface.json').read_text())=={},'Russian source preserved')
for k,v in T.items():
 check(bool(v) and sorted(re.findall(r'\{\d+\}',k))==sorted(re.findall(r'\{\d+\}',v)),'placeholder '+k)
info=plistlib.loads((ios/'Info.plist').read_bytes());check(info['CFBundleDevelopmentRegion']=='en' and set(info['CFBundleLocalizations'])=={'en','ru'},'source locales')
for name,sha in {
 'LauncherAssistantCore.swift':'3da2fcb32425c73041d21707781427cc7167636b3e4096c32b25001d996538a2',
 'LauncherAssistantPublicPlan.swift':'9b0ddcfc23caf8c71518dd58151713e6b17b37e0346c148866262431b73010ad',
 'LauncherAssistantCapabilities.swift':'7b4fcd5c74641a65f70dcd371b76c3b61dd382c69dae869e650ce2fff9676161',
 'LauncherAssistantWire.swift':'0b42a94c6bbb12fa33c9313565c6b6cdf191e0824578ce3bb80c2abe9535a5ea',
 'LauncherAssistantPlan.swift':'1358d60fdb1321e769b2e0b7e91362abbe3f25648fcd68f2763fe99ca458cad3',
 'LauncherAssistantAdminIntent.swift':'096dd3be9389c0e893b82452782aa01240dd5cd1425ec6cbfea98a5313cb622d',
 'LauncherAssistantBatch.swift':'a5ddfbdcbe75c1d35e3cd5104ae48805735845da091639f2c8e43747631afffa',
 'LauncherAssistantInteraction.swift':'e7f804cc14bce49ef2ee23c1622b50c8f3090ad1672d6a9f676315ede9f2bded',
 'LauncherAssistantCloud.swift':'2f2cb5c3a15077d6acd12e2b7b8d4b43a716fcc548aaafa4bb6fddc8585ee34a',
 'HPEBedrockDiagnostic.swift':'706ba32b1ee9c809f60cb613a1e21084006b48062742ba6be963dc91040488de',
 'HPEBedrockDiagnostic.html':'9dc3290fef3321553a08f4edba282d187ce3d3b3b4c5bc77ed158ab88b42d9aa',
 }.items():sha_file(ios/name,sha)
policy=(ios/'ReleasePolicyCore.swift').read_text();check(digest(policy.split('/// Optional schema-1 extension',1)[1].encode())=='258298b876e0cb342da5fbddeb30a982508cb4c7d194fc7355693b0143283145','policy core/cache exact baseline')
check('policy.valid(version: manifest.version, postURL: url)' in policy and 'values.count == changes.count' in policy,'policy gate retained and locale extension validated')
bed=(ios/'HPEBedrockSettingsSection.swift').read_text();check('@AppStorage("hpe.bedrock.experimental.enabled.v1") private var preference = false' in bed,'bedrock default off')
for label,identifier in [('Войти через Microsoft/Xbox','signIn'),('Подключиться','connect')]:
 pattern=r'Button\s*\{\s*\}\s*label:\s*\{\s*Label\(HPELocalize\.text\("'+re.escape(label)+r'"\)[^\n]*\n[^\n]*\.disabled\(true\)\s*\.accessibilityIdentifier\("settings\.bedrock\.'+identifier+r'"\)'
 check(re.search(pattern,bed),'bedrock '+identifier+' remains no-op and disabled')
for name,expressions in {
 'LauncherChatPanel.swift':['Text(verbatim: message.body)','Text(verbatim:pending)'],
 'LauncherChatSocial.swift':['Text(verbatim:post.body)'],
 'LauncherChatDMReports.swift':['Text(verbatim:message.body)','Text(verbatim:item.body)','Text(verbatim:reason)'],
 'LauncherChatModeration.swift':['Text(verbatim:player.nickname)','Text(verbatim:message.nickname)','Text(verbatim:message.body)'],
 'LauncherChatPlayerCard.swift':['Text(verbatim:bio)'],
 'LauncherAssistantUI.swift':['Text(verbatim: line.mine ? line.text : HPELocalize.text(line.text))','Text(verbatim: draft)','Text(speech.partial)'],
 'LauncherChatIdentity.swift':['Text(verbatim:identityText)','kind == .other ? title : HPELocalize.text(title)'],
 }.items():
 text=re.sub(r'\s+','',(ios/name).read_text());
 for expr in expressions:check(re.sub(r'\s+','',expr) in text,'user content '+name+': '+expr)
package=(root/'scripts/package.sh').read_text();check('for language in en ru;' in package and 'cp "ios/Localization/$language.lproj/"*' in package and 'swift_sources=(ios/*.swift)' in package,'actual package integration')
if args.ipa:
 with zipfile.ZipFile(args.ipa) as z:
  names=z.namelist();app_info=[s for s in names if re.fullmatch(r'Payload/[^/]+\.app/Info\.plist',s)]
  check(len(app_info)==1,'single app bundle')
  prefix=app_info[0].removesuffix('Info.plist');data=plistlib.loads(z.read(app_info[0]));check(data['CFBundleDevelopmentRegion']=='en' and set(data['CFBundleLocalizations'])=={'en','ru'},'actual IPA language metadata')
  lproj={s[len(prefix):].split('/')[0] for s in names if s.startswith(prefix) and '.lproj/' in s[len(prefix):] and s[len(prefix):].split('/')[0].endswith('.lproj')};check(lproj=={'en.lproj','ru.lproj'},'exact top-level IPA language dirs')
  for name,sha in resources.items():check(digest(z.read(prefix+name))==sha,'actual IPA exact '+name)
print(f'PASS {n} post-overlay assertions'+(' including actual IPA resources' if args.ipa else ' (source/resource checks; no IPA supplied)'))
