#!/usr/bin/env python3
"""Offline integration/source-contract checks, not a simulator or live provider test."""
import hashlib, plistlib, subprocess, tempfile, shutil, pathlib, sys
P=pathlib.Path
base=P(sys.argv[1]).resolve(); patch=P(sys.argv[2]).resolve()
sha=lambda b:hashlib.sha256(b).hexdigest()
files=('ios/Catalog.swift','ios/GameResources.swift','ios/Info.plist')
def need(x,name):
 if not x: raise SystemExit('FAIL '+name)
 print('PASS', name)
with tempfile.TemporaryDirectory() as td:
 root=P(td)
 for f in files:
  (root/f).parent.mkdir(exist_ok=True,parents=True);shutil.copyfile(base/f,root/f)
 orig={f:(root/f).read_bytes() for f in files}
 def git(*args):subprocess.run(['git','apply',*args,str(patch)],cwd=root,check=True)
 git('--check');git()
 c=(root/files[0]).read_text();g=(root/files[1]).read_text()
 pre=orig[files[0]].decode(); gc=orig[files[1]].decode()
 prev=plistlib.loads(orig[files[2]]);after=plistlib.loads((root/files[2]).read_bytes())
 decl=after.pop('UTImportedTypeDeclarations')
 need(after==prev,'plist non-import keys unchanged')
 need(any(x['UTTypeIdentifier']=='dev.horizonpe.hmod' and 'public.zip-archive' in x['UTTypeConformsTo'] and 'hmod' in x['UTTypeTagSpecification']['public.filename-extension'] for x in decl), 'plist declares imported hmod ZIP type')
 need('Button {importFile(.mods)}' in c and 'if category == .mods {\n            choosingLocalMod = true' in c,'actual Mod menu action routes to its own picker')
 need('.sheet(isPresented:$choosingLocalMod,onDismiss:importSelectedLocalMod)' in c and 'ResourceZIPPicker(contentTypes:[UTType(importedAs:"dev.horizonpe.hmod",conformingTo:.zip), .zip, .data]' in c,'mod picker fixed filters match plist, ZIP and generic data')
 need('UIDocumentPickerViewController(forOpeningContentTypes:contentTypes,asCopy:true)' in g and 'picker.allowsMultipleSelection = false' in g,'picker requests a single copy')
 need('var contentTypes: [UTType] = [.zip, .archive, .data]' in g and 'ResourceZIPPicker { file in' in g,'existing resource ZIP picker defaults preserved')
 need(g[g.index('    final class Coordinator: NSObject, UIDocumentPickerDelegate'):]==gc[gc.index('    final class Coordinator: NSObject, UIDocumentPickerDelegate'):],'delegate one-shot and cancellation unchanged')
 a=c.split('private func importSelectedLocalMod() {',1)[1].split('private var selector',1)[0]
 need('guard let file = selectedModCopy else { return }' in a and a.index('selectedModCopy = nil')<a.index('Task.detached('),'no selection does nothing; consume once before background work')
 need('isRegularFile == true' in a and 'isSymbolicLink != true' in a and 'ResourceZIPPicker.removeImportedCopy(file)' in a and 'try AddonStore.save(file,as:file.lastPathComponent,tab:.mods)' in a,'picker copy filtered, existing validator reached, cleaned up')
 def save(s):return s.split('    static func save(_ source:',1)[1].split('    static func downloadProject(',1)[0]
 need(save(c)==save(pre),'production save, 64 MiB cap, native op 7, collision policy byte-identical')
 need('catalogInstallAlert =' in a and a.index('try AddonStore.save')<a.index('catalogInstallAlert ='),'error reported after sheet dismissal, no success on rejection')
 localHelper=c.split("private func finishLocalInstall() {",1)[1].split("private func finishInstall()",1)[0]
 need('guard tab == .installed else { finishInstall(); return }' in localHelper and 'query = ""' in localHelper and 'installed = AddonStore.installed()' in localHelper and 'finishLocalInstall()' in a,'local success refreshes same-tab list/filter or switches to installed')
 other=c.split('.fileImporter(',1)[1].split('.sheet(isPresented:$choosingLocalMod',1)[0]
 need('try AddonStore.save(file,as:file.lastPathComponent,tab:category)' in other and 'finishLocalInstall()' in other,'successful local texture and shader imports also refresh list')
 ext='case .textures:["zip"]; case .shaders:["zip","hshader"]; case .mods:["hmod"]; case .installed:[]'
 need(ext in c and ext in pre,'separate texture, shader and mod filename acceptance unchanged')
 op='let opcode:Int32 = tab == .mods ? 7 : (tab == .textures ? 0 : (ext=="hshader" ? 2 : 1))'
 need(op in save(c) and 'try checked(opcode,source)' in save(c),'texture ZIP uses 0; shader ZIP uses 1; hshader 2; hmod 7')
 def resource_import(text): return text.split('func importZIP(_ file:',1)[1].split('func removePackage(',1)[0]
 need(resource_import(gc)==resource_import(g) and 'file.pathExtension.caseInsensitiveCompare("zip")' in resource_import(g),'resource archive import and extraction path unchanged')
 def res_sheet(text): return text.split('.sheet(isPresented:$choosing,onDismiss:importSelectedZIP)',1)[1].split('private var packageCard',1)[0]
 need(res_sheet(gc)==res_sheet(g) and 'operation.importZIP(' in res_sheet(g),'resource ZIP button, sheet, selection and dismissal path unchanged')
 need('.fileImporter(isPresented:$importingOtherPackage,allowedContentTypes:importTypes)' in c and 'case .shaders: [.zip,UTType(filenameExtension:"hshader") ?? .data]' in c,'texture and shader provider paths retained')
 need(not any(k in a for k in ['URLSession','URLRequest','UserDefaults','NSLog','print(']),'no network, telemetry or original-mod execution in selection callback')
 print('POST SHA256:',{f:sha((root/f).read_bytes()) for f in files})
 git('-R','--check');git('-R')
 need(all((root/f).read_bytes()==orig[f] for f in files),'reversed patch restores original bytes for all three files')
