"""Post-stage code contract checks. Does not compile or execute the iOS app."""
from pathlib import Path
import sys, hashlib
def read(i):
    return (Path(sys.argv[i])/"crates/horizon-client/src/pe_registry_install.rs").read_text()
base=read(1); new=read(2)
count=0
def check(name,p):
    global count
    assert p,name
    count+=1
    print('PASS',name)
def block(s,a,b):
    i=s.index(a)
    return s[i:s.index(b,i+len(a))]
check("Exact Build111 staged preimage",hashlib.sha256(base.encode()).hexdigest()=='d601e7b665db1ebd246d6065cb2c02e93596e0bc5e55d965fefae8b80db1f03e')
norm=block(new,"fn metadata_url(","type MetaReply")
check("Only official /mods/dist list/role aliases map",all(t in norm for t in ['https://dl.playhorizon.dev/mods/dist/','https://dl.playhorizon.dev/dist/{name}','name=="registry.json"||name=="releases.json"||roles_file(name)','url.to_owned()']) and 'objects' not in norm)
check("No undocumented proxy or alternate host", "https://dl.playhorizon.dev/r2/{tag}/{file}" in new and all(h not in new for h in ["http://","socks5://","proxy_url"]))
get=block(new,"fn get_with_index_timeout(","// The official registry")
oldget=block(base,"fn get_with_index_timeout(","// This cache is")
trust="let trusted = if asset"
trust_end='let response = agent.get'
# Existing allowlist, no credential or port exception, same strict redirects/response caps.
assert block(get,trust,'let file=')==block(oldget,trust,trust_end)
check("Host TLS restriction and HTTPS redirect policy unchanged", 'redirects(0)' in get and 'if asset && matches!(response.status(), 301 | 302 | 303 | 307 | 308)' in get)
check("Expected role successor 404 distinguished from real registry failure","code==404 && !asset && !index && roles_file(file)" in get and "Horizon registry role probe" in get)
check("Failure logging carries only explicit public basename and route",all(t in get for t in ["route={route}, file={file}","[HPE-CONNECTION]","[HPE-HTTP-{code}]"]))
round=block(new,"struct MetadataRound","// Every successful fresh")
check("Aliases share one bounded per-refresh result, including network error",all(t in round for t in ["let actual=metadata_url(url)","self.replies.clear()","entry((actual.clone(),cap))","or_insert_with(||fetch(&actual,cap)).clone()"]))
refresh=block(new,"fn refresh_registry_metadata","// This cache is only content")
check("Official primary and observed R2 run in bounded parallel prefetch", all(t in refresh for t in ["let built_in=[BASE.to_owned(),METADATA_R2.to_owned()]","spawn_scoped(scope,||list_pair(BASE))","spawn_scoped(scope,||list_pair(METADATA_R2))","dist_store::refresh(dir,anchor,&built_in","list_slot(actual,limit)","for worker in workers.into_iter().flatten(){let _=worker.join();}"]))
fresh=block(new,"impl FreshRegistryReplies","fn list_pair")
check("No fallback through explicit HTTP denial", all(t in fresh for t in ['[HPE-HTTP-401]','[HPE-HTTP-403]','[HPE-HTTP-451]','if let Some(reason)=&self.denied {return Err(reason.clone())}']))
check("Network failure cannot authorize stored state",fresh.index("if self.feeds.is_empty()")<fresh.index("let accepted=state.list(Kind::Registry)?"))
check("Accepted snapshot must match live signature, epoch, sequence and digest",all(t in fresh for t in ["dist::check_list(Kind::Registry,bytes,&state.roles)","current.epoch==accepted.epoch","current.seq==accepted.seq","current.digest==accepted.digest"]))
play=block(new,"pub(super) fn fresh_runtime_registry","fn run_impl")
run=block(new,"fn run_impl","let candidates = candidates")
check("Runtime and browse/install both retain fresh confirmed snapshot",all(t in play for t in ["refresh_registry_metadata(&state_dir,&anchor)?","dist_store::with_snapshot","fresh.confirm(&state)?"]) and all(t in run for t in ["refresh_registry_metadata(&state_root,&anchor)?","dist_store::with_snapshot","fresh.confirm(&state)?"]) and "browse_index_object" not in play)
check("No change to actual index object or package routes", 'dist::fill(base,"objects",digest)' in new and 'get(&v.file.url,size,true)' in new)
cache=block(new,"fn catalog_cache_dir","fn target")
check("Cache directory creation safely contained in app Library",all(t in cache for t in ["hpe_paths::container(root).ok()?.join","library.canonicalize()","fs::create_dir(&caches)","caches.canonicalize()","caches.symlink_metadata().is_ok_and(|m|m.is_dir())"]))
stored=block(new,"fn browse_index_object","fn catalog_cache_dir")
check("Disk cache reads bounded and validates full exact pin",all(t in stored for t in ["16*1024*1024","file.take(cap as u64+1)","pinned_index_bytes(&bytes,digest,cap)","stage.persist(dir.join(name))"]))
check("Browse-only persistent cache is read after fresh accepted signature, install redownloads",run.index("fresh.confirm(&state)?")<run.index("browse_index_object(caches.as_deref()") and "download_checked_index(&registry.bases,&registry.index.sha256,cap,false)?" in run)
check("Live timing and cache layer logged",all(t in new for t in ["elapsed_ms={}, fresh_replies={}","source=disk-cache","source=raw-memory","source=verified-network","source=parsed-memory"]))
# Integration code unrelated to transport remains byte-identical.
check("Selection, version/byte size filters, and package installation unchanged",block(base,"fn target(","// Production admission source only.")==block(new,"fn target(","// Production admission source only.") and block(base,"let candidates = candidates","#[cfg(test)]")==block(new,"let candidates = candidates","#[cfg(test)]"))
check("Three transport and existing cache regression tests included",all(t in new for t in ['fn metadata_alias_only_for_official_signed_lists','fn duplicate_metadata_aliases_share_only_one_attempt_per_round','fn fresh_registry_keeps_real_mirror_reply_and_never_reuses_error','fn catalog_browse_cache_requires_current_size_and_pin']))
print(count,"source contract checks passed")
