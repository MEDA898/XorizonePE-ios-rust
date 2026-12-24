#!/usr/bin/env python3
"""Verify the actual patched Swift sources, not a rewritten model."""
from pathlib import Path
import re, subprocess, sys, tempfile
repo=Path(sys.argv[1])
swift=sys.argv[2] if len(sys.argv)>2 else 'swiftc'
src={name:(repo/'ios'/name).read_text() for name in [
    'LauncherChatService.swift','LauncherChatSocial.swift','LauncherChatIdentity.swift',
    'LauncherChatPlayerCard.swift','LauncherChatPanel.swift']}
def extract(file, name):
    s=src[file]
    start=s.index('struct '+name+':')
    opening=s.index('{',start)
    depth=1
    end=opening+1
    while depth:
        depth+=(s[end]=='{')-(s[end]=='}')
        end+=1
    return s[start:end]
service='LauncherChatService.swift'; social='LauncherChatSocial.swift'
models='\n'.join([extract(service,'LauncherChatProfile'),extract(service,'LauncherChatPlayerCardData'),
                  extract(social,'ChatSocialPeer'),extract(social,'ChatSocialAuthorStyle')])
# Linux cannot import SwiftUI; only stub the dependent appearance/bubble types.
support='''import Foundation
struct ChatBubbleStyle: Decodable,Equatable,Sendable {}
struct LauncherChatPlayerAppearance {
    let nickname:String; let prefix:String?; let admin:Bool; let tester:Bool; let publicID:Int64?
    init(nickname:String,prefix:String?,admin:Bool,tester:Bool,publicID:Int64?) {
        self.nickname=nickname;self.prefix=prefix;self.admin=admin;self.tester=tester; self.publicID=publicID
    }
}
'''
checks=r'''
let decoder=JSONDecoder()
let uid="10000000-0000-4000-8000-000000000001"
func read<T:Decodable>(_ t:T.Type,_ raw:String) throws -> T {
    try decoder.decode(t,from:Data(raw.utf8))
}
let older:LauncherChatProfile=try read(LauncherChatProfile.self,"{\"user_id\":\"\(uid)\",\"nickname\":\"Old\"}")
precondition(older.public_id == nil)
let fresh:LauncherChatProfile=try read(LauncherChatProfile.self,"{\"user_id\":\"\(uid)\",\"nickname\":\"New\",\"public_id\":1}")
precondition(fresh.public_id == 1 && fresh.user_id == older.user_id)
let card:LauncherChatPlayerCardData=try read(LauncherChatPlayerCardData.self,"{\"nickname\":\"Player\",\"public_id\":9223372036854775807}")
precondition(card.public_id == Int64.max)
let guest:LauncherChatPlayerCardData=try read(LauncherChatPlayerCardData.self,"{\"nickname\":\"Guest-visible\"}")
precondition(guest.public_id == nil)
let peer:ChatSocialPeer=try read(ChatSocialPeer.self,"{\"id\":\"\(uid)\",\"nickname\":\"New\",\"public_id\":9,\"prefix\":\"Создатель\",\"is_admin\":true,\"is_tester\":true}")
precondition(peer.publicAppearance.publicID == 9 && peer.publicAppearance.nickname == "New" && peer.publicAppearance.prefix == "Создатель" && peer.publicAppearance.admin && peer.publicAppearance.tester)
let oldPeer:ChatSocialPeer=try read(ChatSocialPeer.self,"{\"id\":\"\(uid)\",\"nickname\":\"Old\"}")
precondition(oldPeer.public_id == nil)
let direct=ChatSocialPeer(id:peer.id,nickname:peer.nickname,friends:nil,outgoing:nil,thread:nil,public_id:peer.public_id,prefix:peer.prefix,is_admin:peer.is_admin,is_tester:peer.is_tester)
precondition(direct.public_id == 9)
let style:ChatSocialAuthorStyle=try read(ChatSocialAuthorStyle.self,"{\"nickname\":\"New\",\"public_id\":9}")
precondition(style.public_id == 9)
print("8 Swift JSON/model compatibility checks passed")
'''
with tempfile.TemporaryDirectory() as work:
    p=Path(work)/'main.swift'; p.write_text(support+models+'\n'+checks)
    exe=Path(work)/'test'
    subprocess.run([swift,str(p),'-o',str(exe)],check=True)
    subprocess.run([str(exe)],check=True)
    subprocess.run([swift,'-frontend','-parse',*[str(repo/'ios'/name) for name in src]],check=True)
# Identity renders a single Text alongside existing modifiers and preserves ordinary chat.
identity=src['LauncherChatIdentity.swift']
assert 'var showPublicID = false' in identity
assert 'guard showPublicID, let number=appearance.publicID' in identity
assert 'Text(verbatim:identityText)' in identity and '.modifier(ChatAccent(tint:badge.tint' in identity
assert 'ID \\(number)' in identity and 'TimelineView(.animation' in identity
assert 'showPublicID:true' in src['LauncherChatPlayerCard.swift']
assert 'launcher-chat-own-identity' in src['LauncherChatPanel.swift']
assert 'ChatIdentity(appearance:appearance).contentShape(Rectangle())' in src['LauncherChatPanel.swift']
assert 'ChatIdentity(appearance:author)\n' in src[social]
assert 'ChatIdentity(appearance:author,showPublicID:true)' in src[social]
assert 'Имя или ID игрока' in src[social] and 'model.findChatPlayers(keyword)' in src[social]
assert 'let exact=peers.filter { $0.nickname==target }' in src[social]
assert 'publicID.flatMap { $0 > 0 ? $0 : nil }' in src['LauncherChatPlayerCard.swift']
print('Swift parse and 12 source integration checks passed')
