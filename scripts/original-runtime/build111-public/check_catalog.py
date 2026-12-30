"""Static post-stage contract / read-only route fixtures; no device or compiler assumed.
Usage: python check_catalog.py <host-root> <engine-root>
"""
from pathlib import Path
import re,sys
ui=(Path(sys.argv[1])/'ios/Catalog.swift').read_text(); engine=(Path(sys.argv[2])/'crates/horizon-client/src/pe_registry_install.rs').read_text()
def block(s,start,end): return s[s.index(start):s.index(end,s.index(start)+len(start))]
def check(n,v):
 assert v,n
 print("PASS",n)
queue=block(ui,"private actor BrowseQueue","private struct HorizonPageReply")
check("Cancelled searches cannot acquire the network slot",queue.index("Task.checkCancellation()")<queue.index("invokeHorizon"))
fetch=block(ui,"static func horizonVerified","static func installHorizon")
check("Structured browse awaits the serial queue", "await browseQueue.page(request)" in fetch and "Task.detached" not in fetch)
check("Native page validation still gates display",fetch.index("guard page.valid")<fetch.index("page.cards.map"))
check("Install entry point is not cached", "invokeHorizon(request,install:true)" in block(ui,"static func installHorizon","private static func invokeHorizon"))
card=block(ui,"if failedBrowseTab == tab","Button(HPELocalize.text(\"Повторить\"))")
check("Fixed category link and retry control", "AddonStore.browseURL(for:tab)" in card and "Link(destination:url)" in card)
check("Fallback only exposes bounded text, no install authority", ui.count('previousTitles[request.tab.rawValue]=page.entries.prefix(12).map { String($0.title.prefix(96)) }')==2 and "Text(verbatim:titles.joined" in card and "install(" not in card and "showPreviousTitles && entries.isEmpty && key.query.isEmpty" in card)
check("Stale async failures suppressed","guard !Task.isCancelled,key==request else { return }\n            failedBrowseTab=request.tab" in ui and "guard !Task.isCancelled,key==request else {return}\n            failedBrowseTab=request.tab" in ui)
check("Denied or unverified responses do not enable fallback titles","showPreviousTitles = [408,429,500,502,503,504].contains(http)" in ui and "previewOK:[408,429,500,502,503,504].contains(http.code)" in ui and "showPreviousTitles=false" in ui)
check("Bilingual actionable labels", all(x in ui for x in ["Открыть официальный каталог","Open official catalog","Ранее загружено","Previously loaded","Не удалось связаться с Modrinth","Could not reach Modrinth"]))
check("One failed Modrinth page can retry its exact offset without dropping the list", "offset==nextOffset" in card+ui and "await loadMore(offset,for:retryKey)" in ui and 'status=""; failedPageOffset=nil; failedBrowseTab=nil' in ui)
read=block(engine,"fn browse_index_object","fn target")
check("Bounded reads and array length/hash on disk hit", "16*1024*1024" in read and "m.is_file() && m.len()==cap as u64" in read and "file.take(cap as u64+1)" in read and "pinned_index_bytes(&bytes,digest,cap)" in read)
check("Cache writes atomic and best effort", "NamedTempFile::new_in(dir)" in read and "stage.persist(dir.join(name))" in read and "HorizonPE-catalog-index-v1.bin" in read)
entry=block(engine,"let _install_guard = if install","let candidates = candidates")
check("Fresh signed snapshot required before any persistent-cache use",entry.index("dist_store::refresh")<entry.index("dist_store::with_snapshot")<entry.index("dist::check_list")<entry.index("browse_index_object"))
check("No added runtime/install offline authority",engine.count("browse_index_object(")==1+1+8 and "download_checked_index(&registry.bases,&registry.index.sha256,cap,false)?" in entry and "browse_index_object" not in block(engine,"pub(super) fn fresh_runtime_registry","let _install_guard = if install"))
check("Diagnostic logs contain neither URLs nor response bodies",all("{url}" not in l and "as_str" not in l and "body" not in l for l in engine.splitlines() if 'log::warn!("Horizon registry' in l))
# Drive four fixture requests through the actual Swift dispatch predicates and filter literals,
# parsed intentionally narrowly (an unrecognized routing expression fails the test).
q=block(ui,"@MainActor private func reload","@MainActor private func loadMore")
probe=block(ui,"private var source:CatalogSource","@State private var query")
cat,src1,src2=re.search(r'tab == \.(\w+) \? \.(\w+) : \.(\w+)',probe).groups()
local=re.search(r'if request.tab == \.(\w+) \{ installed=AddonStore.installed\(\);fetching=false;return',q).group(1)
no_m_source,no_m_tab=re.search(r'modrinthPage:CatalogPage\? = request.source == \.(\w+) \|\| request.tab == \.(\w+) \? nil :\s*AddonStore.fromModrinth',q).groups()
no_h_source=re.search(r'horizonVerified:CatalogPage\? = request.source == \.(\w+) \? nil :\s*AddonStore.horizonVerified',q).group(1)
project=dict(re.findall(r'case \.(\w+):"([^"]*)"',block(ui,'var projectType:String','var horizonKinds:Set')))
sample={'textures':({'Modrinth'},'resourcepack'),'shaders':({'Modrinth'},'shader'),'mods':({'Horizon'},'mod'),'installed':(set(),'')}
for tab, (calls,typ) in sample.items():
 source=src1 if tab==cat else src2
 out=set()
 if tab!=local:
  if source!=no_m_source and tab!=no_m_tab: out.add('Modrinth')
  if source!=no_h_source: out.add('Horizon')
 check('read-only '+tab+' route and project filter fixture',out==calls and project.get(tab)==typ)
check("Modrinth search never installs", "install(" not in block(ui,"static func fromModrinth","private static func previewURL"))
check("No stale source snapshots masquerade as an installed item", "AddonStore.installed()" in q and "previousTitles" not in block(ui,"private var allInstalled:","private static let orbitalEntry"))
