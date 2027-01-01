"""Check actual settings route, hidden stale state and inaccessible assistant targets."""
from pathlib import Path
import os,re,subprocess,sys,tempfile
def need(ok,msg):
    if not ok:raise RuntimeError(msg)
root=Path(sys.argv[1]).resolve()
subprocess.run([sys.executable,str(Path(__file__).with_name('stage_bedrock.py')),str(root),'verify'],check=True)
app=(root/'ios/App.swift').read_text()
workspace=(root/'ios/PanoramaWorkspace.swift').read_text()
start=app.index('@ViewBuilder private func settings(')
settings=app[start:app.index('    private func presetButton(',start)]
need('HPEBedrockSettingsSection' not in app and 'bedrock' not in settings.lower(),'Bedrock view must not be constructed by settings')
need('if look == .panorama' in settings and '} else {' in settings,'both layout branches remain')
for name in ('launcherViewCard','gameDisplay','gameMemory','smoothness','benchmarkCard','appearance','about'):
    need(name in settings,'retain existing settings content: '+name)
for f in (root/'ios').rglob('*.swift'):
    if f.name=='HPEBedrockSettingsSection.swift':continue
    s=f.read_text()
    need(not re.search(r'HPEBedrockSettingsSection\s*\(|PanelChapter\.bedrock\b|chapter\s*:\s*\.bedrock\b|settings\.bedrock\.',s),'unexpected visible Bedrock route in '+str(f.relative_to(root)))
# Keep the raw chapter ID and symbol as inert internal data.
a=workspace.index('enum PanelChapter: String')
b=workspace.index('private struct SelectedPanoramaChapterKey:',a)
enum_and_routes=workspace[a:b]
expr=re.search(r'let activeChapter: PanelChapter\? = (.+)',workspace)
guard=re.search(r'guard visible, chapters\.contains\(request\.chapter\) else \{ assistantDidReveal\(request,false\); return \}',workspace)
need(expr is not None and guard is not None,'missing actual route and assistant validation')
need('case bedrock = "Bedrock-серверы"' in enum_and_routes,'internal Bedrock chapter retained')
need('case .bedrock: "server.rack"' in enum_and_routes,'internal Bedrock symbol retained')
# Compile the exact production enum, Page.chapters extension, active selection
# expression and guide callback membership check; stub only host UI surroundings.
# No UIKit simulator or server activity is required, and no preference writes occur.
src='''
enum Launcher {
    enum Page: CaseIterable {
        case controls, catalog, profile, settings, resources, news, assistant, assistantDM
    }
}
'''+enum_and_routes+'''
func active(_ selectedChapter: PanelChapter?, _ chapters: [PanelChapter],
            split: Bool, switchesChapters: Bool) -> PanelChapter? {
    return '''+expr.group(1)+'''
}
struct Request { let chapter: PanelChapter }
func guided(_ request: Request, _ chapters: [PanelChapter], visible: Bool) -> Bool {
    var selected = false
    func assistantDidReveal(_ request: Request, _ permitted: Bool) {}
    func reveal() {
        '''+guard.group(0)+'''
        selected = true
    }
    reveal()
    return selected
}
func need(_ value: Bool, _ why: String) {
    if !value { fatalError(why) }
}
@main struct BedrockRouteTest {
    static func main() {
        let pages = Launcher.Page.allCases
        let settings = Launcher.Page.settings.chapters
        need(settings == [.theme,.layout,.display,.memory,.benchmark,.about],"all other settings/order retained")
        need(Launcher.Page.controls.chapters == [.hudControls,.actions,.inventory],"controls retained")
        need(Launcher.Page.profile.chapters == [.player,.skin],"profile retained")
        need(Launcher.Page.resources.chapters == [.package,.source],"resources retained")
        for page in [Launcher.Page.catalog,.news,.assistant,.assistantDM] {
            need(page.chapters.isEmpty,"untouched pages")
        }
        let hidden = PanelChapter(rawValue:"Bedrock-серверы")!
        need(hidden == .bedrock && hidden.symbol == "server.rack","internal data retained")
        for page in pages {
            let chapters=page.chapters
            need(!chapters.contains(hidden),"never listed")
            need(active(hidden,chapters,split:true,switchesChapters:true) == chapters.first,"stale selection falls back")
            need(active(hidden,chapters,split:false,switchesChapters:true) == nil,"compact has no hidden selected chapter")
            need(active(hidden,chapters,split:true,switchesChapters:false) == nil,"non-switching panels unchanged")
            need(!guided(Request(chapter:hidden),chapters,visible:true),"injected hidden chapter refused")
            need(!guided(Request(chapter:hidden),chapters,visible:false),"hidden non-visible chapter refused")
            for chapter in chapters {
                need(active(chapter,chapters,split:true,switchesChapters:true) == chapter,"visible route retained")
                need(guided(Request(chapter:chapter),chapters,visible:true),"valid guided route retained")
                need(!guided(Request(chapter:chapter),chapters,visible:false),"invisible valid route refused")
            }
        }
        print("HPE_B115_BEDROCK_UI_ROUTING_SWIFT_PASS")
    }
}
'''
swift=os.environ.get('SWIFTC','swiftc')
with tempfile.TemporaryDirectory() as td:
    d=Path(td);fixture=d/'fixture.swift';fixture.write_text(src)
    subprocess.run([swift,'-frontend','-parse','-swift-version','5',str(root/'ios/App.swift'),str(root/'ios/PanoramaWorkspace.swift')],check=True)
    subprocess.run([swift,'-swift-version','5','-parse-as-library',str(fixture),'-o',str(d/'test')],check=True)
    subprocess.run([str(d/'test')],check=True)
print('HPE_B115_BEDROCK_UI_ONLY_TEST_PASS')
