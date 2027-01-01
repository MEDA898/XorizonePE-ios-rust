extension ViewLogicFixture {
    func check() async throws -> Int {
        var count = 0
        func expect(_ test:Bool,_ caseName:String) { precondition(test,caseName); count += 1 }
        let tx = model.transport!
        let lifetime = ["ok":true,"linked":true,"tier":"premium","premium":true,"lifetime":true,"expires_at":NSNull()] as [String:Any]
        let normal = ["ok":true,"linked":false,"tier":"free","premium":false,"lifetime":false,"expires_at":NSNull()] as [String:Any]
        func load(_ payload:[String:Any]) async throws {
            tx.reply = try JSONSerialization.data(withJSONObject:payload)
            let start = key
            let t = Task { await update(for: start) }
            for _ in 0..<200 {
                try await Task.sleep(nanoseconds:1_000_000)
                if sample?.key == start { break }
            }
            t.cancel(); await t.value
            precondition(sample?.key == start)
        }
        expect(title == "Базовый доступ: Free" && verification == "Проверяем Premium…","checking never represents a server Free decision")
        try await load(lifetime)
        expect(title == "Ваш план: Premium","shows server Premium")
        expect(detail == "Действие: бессрочное","lifetime caption")
        let currentKey = key
        for (n, phrase) in [(1,"Истекает через: 1 дн."),(2,"Истекает через: 2 дн."),(11,"Истекает через: 11 дн."),(21,"Истекает через: 21 дн."),(25,"Истекает через: 25 дн.")] {
            sample = .init(key:currentKey,value:.premiumUntil(Date().addingTimeInterval(30*86400)),at:Date(),remainingDays:n)
            expect(detail == phrase,"duration from server and correct plural")
        }
        expect(model.telegramLinkedAccount == model.myID,"both use same RPC")
        expect(tx.requests.count == 1,"one initial status read")
        model.myID=UUID()
        expect(title == "Базовый доступ: Free" && verification == "Проверяем Premium…","not old when account changes")
        try await load(normal)
        expect(title == "Ваш план: Free","shows server Free")
        let requestsBefore = tx.requests.count; await update(for:key)
        expect(tx.requests.count == requestsBefore + 1,"Free read finishes immediately after one request, no timers")
        expect(detail == "Действие: бессрочное","indefinite base Free")
        model.generation=UUID()
        expect(display == nil,"separate session, same actor")
        try await load(lifetime)
        phase = .background
        expect(display == nil,"hidden when inactive")
        phase = .active; retry += 1
        expect(display == nil,"retry invalidates previous sample")
        tx.fail=true;try await load(normal)
        expect(title == "Базовый доступ: Free" && verification == "Premium не удалось проверить","transport failure is not server-confirmed Free")
        tx.fail=false;try await load(["ok":true,"linked":true])
        expect(title == "Базовый доступ: Free" && verification == "Premium не удалось проверить","missing plan is not server-confirmed Free")
        sample = .init(key:key,value:.premiumLifetime,at:Date().addingTimeInterval(-61))
        expect(display == .premiumLifetime,"same visible session retains label without background polls")
        sample = .init(key:key,value:.premiumUntil(Date().addingTimeInterval(-2)),at:Date())
        expect(display == nil,"expired no longer Premium")
        model.signedIn=false;model.myID=nil
        expect(title == "Ваш план: Free" && detail == "Действие: бессрочное" && verification == nil,"guest immediately sees indefinite Free")
        let guestCount = tx.requests.count; await update(for:key)
        expect(tx.requests.count == guestCount,"guest makes zero plan calls")
        return count
    }
}
