"""Verify every staged constructor and compile/run the extracted call graph on the host.

This is a compiler check of the actual constructor declarations and call expressions
using minimal host-only SwiftUI stand-ins; the full Apple SDK typecheck still must run.
"""
import os,re,sys,subprocess,tempfile
from pathlib import Path
from stage_recovery import HERE,verify
import json
root=Path(sys.argv[1]).resolve()
files=json.loads((HERE/'recovery-manifest.json').read_text())['files']
verify(root,files,'after')
source={p.name:p.read_text() for p in (root/'ios').glob('*.swift')}
names={
 'HorizonVisualsHome':[('App.swift','chatModel:chatModel'),('HorizonVisuals.swift','chatModel:chatModel')],
 'VisualsRecoveryLink':[('PlayerSkins.swift','chatModel:chatModel')],
 'PlayerSkinPanel':[('App.swift','chatModel:chatModel'),('App.swift','chatModel:chatModel')]
}
for name,want in names.items():
 got=sorted((file,re.sub(r'\s+','',m.group(1))) for file,s in source.items() for m in re.finditer(r'\b'+name+r'\s*\(([^()]*)\)',s))
 if got!=sorted(want):raise AssertionError((name,got,want))
app=source['App.swift'];visuals=source['HorizonVisuals.swift'];skins=source['PlayerSkins.swift']
def between(s,a,b):
 assert s.count(a)==1,a
 i=s.index(a);j=s.index(b,i)
 return s[i:j]
def exact(s,pattern):
 m=re.findall(pattern,s,re.M)
 assert len(m)==1,(pattern,len(m))
 return m[0]
fields_home=between(visuals,'struct HorizonVisualsHome: View {\n','    private var ru: Bool')
fields_recovery=between(visuals,'struct VisualsRecoveryLink: View {\n','    var body: some View')
fields_skin=between(skins,'struct PlayerSkinPanel: View {\n','    private var active: SkinPreset')
assert all('@ObservedObject var chatModel: LauncherChatModel' in x for x in [fields_home,fields_recovery,fields_skin])
assert all('LauncherChatModel()' not in x for x in [fields_home,fields_recovery,fields_skin])
owner=exact(app,r'^    @StateObject private var chatModel = LauncherChatModel\(\)$')
assert app.count('LauncherChatModel()')==1
direct=exact(app,r'^\s+(HorizonVisualsHome\(chatModel:chatModel\))\.onAppear \{ launcherPageIsPresented = true \}$')
recovery=exact(visuals,r'^\s+(HorizonVisualsHome\(chatModel:chatModel\))$')
skin=exact(skins,r'^\s+(VisualsRecoveryLink\(chatModel:chatModel\))$')
profile=between(app,'    @ViewBuilder var profile: some View {\n','    private var profileIdentityCard: some View {')
assert '.fullScreenCover(isPresented: $showing, onDismiss: { off = !HorizonVisualsSwitch.isOn }) {' in visuals
assert '.onAppear { off = !HorizonVisualsSwitch.isOn }' in visuals
assert 'HorizonVisualsAnnouncement { start in' in app
fixture=r'''
import Foundation
final class LauncherChatModel {}
@propertyWrapper struct ObservedObject<T> { var wrappedValue: T }
@propertyWrapper struct StateObject<T> { var wrappedValue: T }
@propertyWrapper struct State<T> {
 var wrappedValue: T
 var projectedValue: T { wrappedValue }
 init(wrappedValue: T) { self.wrappedValue=wrappedValue }
}
@propertyWrapper struct AppStorage<T> {
 var wrappedValue: T
 init(wrappedValue: T, _ key: String) { self.wrappedValue=wrappedValue }
}
struct Env {
 var dismiss = {}
 var accessibilityReduceMotion = false
 var dynamicTypeSize = false
 var accessibilityReduceTransparency = false
}
@propertyWrapper struct Environment<T> {
 var wrappedValue: T
 init(_ path: KeyPath<Env,T>) { wrappedValue=Env()[keyPath:path] }
}
final class VisualsTestAccess { static let shared=VisualsTestAccess() }
enum HorizonVisualsSwitch { static let isOn=false }
enum LauncherLook { case panorama,classic; static let key="look" }
struct SkinSelection { static func load() -> SkinSelection { SkinSelection() } }
protocol View { var models: [LauncherChatModel] { get } }
extension View { var models: [LauncherChatModel] { [] } }
struct Noop: View {}
struct Combined: View { let models: [LauncherChatModel] }
@resultBuilder enum ViewBuilder {
 static func buildBlock(_ content: any View...) -> Combined { Combined(models:content.flatMap{$0.models}) }
 static func buildEither(first: Combined) -> Combined { first }
 static func buildEither(second: Combined) -> Combined { second }
}
enum Chapter { case player,skin }
struct PanoramaChapterContent<V:View>:View {
 let child: V
 init(chapter: Chapter,@ViewBuilder content: () -> V) { child=content() }
 var models: [LauncherChatModel] { child.models }
}
struct PanoramaProfileIdentity: View {
 init(nick: String,validateNick: (String)->String?) {}
}
'''
fixture+=fields_home+"    var models: [LauncherChatModel] { [chatModel] }\n}\n"
fixture+=fields_recovery+"    var models: [LauncherChatModel] { "+recovery+".models }\n}\n"
fixture+=fields_skin+"    var models: [LauncherChatModel] { "+skin+".models }\n}\n"
fixture+='struct Launcher {\n'+owner+'\n    let look: LauncherLook\n    @State private var nick="Player"\n    var profileIdentityCard: some View { Noop() }\n    func rust(_ nick: String) -> String? { nil }\n'
fixture+=profile
fixture+='    var direct: HorizonVisualsHome { '+direct+' }\n'
fixture+='''    func check() { precondition(profile.models.count == 1); precondition(profile.models[0] === chatModel); precondition(direct.chatModel === chatModel) }
}
let classic=Launcher(look:.classic)
classic.check()
let panorama=Launcher(look:.panorama)
panorama.check()
precondition(classic.direct.chatModel !== panorama.direct.chatModel)
print("HPE_B115_SHARED_RECOVERY_CHAT_SWIFT_IDENTITY_PASS")
'''
swiftc=os.environ.get('SWIFTC','swiftc')
with tempfile.TemporaryDirectory(prefix='hpe-recovery-check-') as tmp:
 path=Path(tmp)/'ConstructorFixture.swift';path.write_text(fixture)
 # Parse complete actual sources; fixture type-check/execution tests all constructors and identity.
 subprocess.run([swiftc,'-frontend','-parse',*[str(root/p) for p in files]],check=True)
 out=Path(tmp)/'ConstructorFixture'
 subprocess.run([swiftc,'-swift-version','5',str(path),'-o',str(out)],check=True)
 subprocess.run([str(out)],check=True)
print('HPE_B115_SHARED_RECOVERY_ALL_CALLS_AND_SOURCE_PARSE_PASS')
