import Foundation

// Deliberately outside the model action vocabulary. No lookup is made for an
// ambiguous target, an ordinary question or a quoted command in a message.
struct AssistantAdminIntent: Equatable {
    enum Change: Equatable { case tester(Bool), crown(String,remove:Bool), block, unblock }
    let change: Change
    let nickname: String? // nil means the authenticated actor, never the launcher nickname

    static func isSensitive(_ text:String) -> Bool {
        let words = text.lowercased()
        return ["заблок","разблок","бан ","префикс","корон","модерац","админ","тестер"].contains(where:words.contains)
    }

    static func parse(_ text:String) -> Self? {
        guard text.count < 160, !text.contains("?"), !text.unicodeScalars.contains(where:{
            $0.properties.isBidiControl || CharacterSet.controlCharacters.contains($0)
        }) else { return nil }
        var tokens = text.trimmingCharacters(in:CharacterSet(charactersIn:" .!"))
            .split(separator:" ").map(String.init)
        if tokens.first?.lowercased() == "админ" { tokens.removeFirst() }
        guard tokens.count >= 2 else { return nil }
        let verb = tokens.removeFirst().lowercased()
        func valid(_ name:String) -> Bool {
            (3...24).contains(name.count) && name.range(of:#"^[\p{L}0-9][\p{L}0-9_-]*$"#,options:.regularExpression) != nil
        }
        if ["заблокируй","разблокируй"].contains(verb) {
            if tokens.first?.lowercased() == "игрока" { tokens.removeFirst() }
            if tokens.suffix(2).map({$0.lowercased()}) == ["в","чате"] { tokens.removeLast(2) }
            guard tokens.count == 1, valid(tokens[0]), !["мне","меня","себя"].contains(tokens[0].lowercased()) else { return nil }
            return .init(change:verb == "заблокируй" ? .block : .unblock,nickname:tokens[0])
        }
        let remove = ["сними","убери"].contains(verb)
        guard remove || ["выдай","дай","поставь","назначь"].contains(verb),
              let kind = tokens.firstIndex(where:{ ["префикс","значок","корону"].contains($0.lowercased()) })
        else { return nil }
        tokens.remove(at:kind)
        if let index = tokens.firstIndex(where:{ ["игроку","игрока","у","для"].contains($0.lowercased()) }) {
            tokens.remove(at:index)
        }
        guard tokens.count == 2 else { return nil }
        let labels = ["создатель":"Создатель","сооснователь":"Сооснователь","тестер":"Тестер"]
        let cleaned = tokens.map { $0.lowercased().trimmingCharacters(in:CharacterSet(charactersIn:"«»\"“”")) }
        let indices = cleaned.indices.filter { labels[cleaned[$0]] != nil }
        guard indices.count == 1, let i = indices.first, let badge = labels[cleaned[i]] else { return nil }
        let name = tokens[1-i]
        let me = ["мне","себе","меня"].contains(name.lowercased())
        guard me || valid(name) else { return nil }
        let change:Change = badge == "Тестер" ? .tester(!remove) : .crown(badge,remove:remove)
        return .init(change:change,nickname:me ? nil : name)
    }
}

struct AssistantAdminTarget: Equatable {
    let actor:UUID
    let user:UUID
    let exact:String
    let record:Int64?
    let intent:AssistantAdminIntent
    let currentPrefix:String?
    let currentTester:Bool
    var label:String {
        switch intent.change {
        case .block: "Запретить отправку в общий чат"
        case .unblock: "Снять запрет отправки в общий чат"
        case .tester(let enabled): enabled ? "Выдать значок «Тестер»" : "Снять значок «Тестер»"
        case .crown(let prefix,let remove): (remove ? "Снять" : "Выбрать") + " префикс «" + prefix + "»"
        }
    }
}

struct AssistantAdminTicket {
    let id = UUID()
    let target:AssistantAdminTarget
    let created = ProcessInfo.processInfo.systemUptime
    private(set) var consumed = false

    mutating func consume(_ id:UUID, actor:UUID?, input:String, voice:Bool, now:TimeInterval = ProcessInfo.processInfo.systemUptime) -> AssistantAdminTarget? {
        guard !consumed, self.id == id, actor == target.actor, (0...60).contains(now-created) else { return nil }
        if voice {
            guard input.lowercased().trimmingCharacters(in:CharacterSet(charactersIn:" .!")) == "да" else { return nil }
        } else {
            guard input.utf8.elementsEqual(target.exact.utf8) else { return nil }
        }
        consumed = true
        return target
    }
}
