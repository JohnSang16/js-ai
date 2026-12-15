import Foundation

/// One saved ask chat. The title is its first question, like any LLM chat list.
struct Chat: Codable, Identifiable, Equatable {
    var id = UUID()
    var turns: [ChatTurn] = []
    var updated = Date()
    var title: String { turns.first.map { String($0.question.prefix(60)) } ?? "new chat" }
    /// The first line of the latest answer, for the chat list.
    var preview: String? {
        guard let a = turns.last?.reply?.answer else { return nil }
        let line = a.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        return String(line.replacingOccurrences(of: "**", with: "").prefix(90))
    }
}

/// Ask chats live on the agent (spec 29); the file here is the cache for offline and speed.
enum ChatStore {
    private static var file: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("chats.json")
    }

    static func load() -> [Chat] {
        guard let data = try? Data(contentsOf: file),
              var chats = try? JSONDecoder().decode([Chat].self, from: data) else { return [] }
        // a question still waiting when the app closed will never get its answer
        for c in chats.indices {
            for t in chats[c].turns.indices where chats[c].turns[t].reply == nil { chats[c].turns[t].failed = true }
        }
        return chats.sorted { $0.updated > $1.updated }
    }

    private static func write(_ chats: [Chat]) {
        try? JSONEncoder().encode(chats.filter { !$0.turns.isEmpty }).write(to: file, options: .atomic)
    }

    /// Saves here at once, then sends only what changed to the agent.
    static func save(_ chats: [Chat], _ c: APIClient?) {
        let old = Dictionary(load().map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        write(chats)
        guard let c else { return }
        let kept = chats.filter { !$0.turns.isEmpty }
        let changed = kept.filter { old[$0.id] != $0 }
        let gone = Set(old.keys).subtracting(kept.map(\.id))
        Task {
            for ch in changed { await put(ch, c) }
            for id in gone { try? await c.send("DELETE", "/chats/\(id.uuidString)") }
        }
    }

    @discardableResult
    private static func put(_ ch: Chat, _ c: APIClient) async -> Bool {
        guard let body = try? JSONEncoder().encode(ch) else { return false }
        return (try? await c.putRaw("/chats/\(ch.id.uuidString)", json: body)) != nil
    }

    /// The agent's list merged with this phone's: newer copy wins, and a chat only here
    /// (its upload failed, say offline) is kept and sent again, so nothing is ever dropped.
    static func sync(_ c: APIClient?) async -> [Chat] {
        guard let c else { return load() }
        let local = load()
        guard let data = try? await c.getData("/chats"),
              let remote = try? JSONDecoder().decode([Chat].self, from: data) else { return local }
        var merged = Dictionary(remote.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for ch in local where (merged[ch.id]?.updated ?? .distantPast) < ch.updated {
            merged[ch.id] = ch
            await put(ch, c)
        }
        write(Array(merged.values))
        return load()
    }
}
