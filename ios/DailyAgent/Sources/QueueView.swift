import SwiftUI

/// Spec 31: the whole ranked list as a queue. Hold and drag to reorder; the top row is the #1 everywhere.
struct QueueView: View {
    @EnvironmentObject var state: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var items: [RankedTask] = []
    @State private var loading = true
    @State private var topId: Int?
    @State private var filter = 0  // 0: what can be my #1, 1: reminders only

    /// Spec 31: reminders only lead when I place them, so the #1 queue is everything else plus those.
    private var shown: [RankedTask] {
        filter == 0 ? items.filter { $0.source != "reminders" || $0.placed == true } : items.filter { $0.source == "reminders" }
    }

    private func move(_ from: IndexSet, _ to: Int) {
        var list = shown
        let moved = from.map { list[$0].id }
        list.move(fromOffsets: from, toOffset: to)
        // only the rows down to where I dropped it become my order; the rest stay automatic
        let last = list.lastIndex { moved.contains($0.id) } ?? 0
        Task { await save(list.prefix(through: last).map(\.id)) }
    }

    /// Puts a reminder at the very top, keeping the order I already set below it.
    private func makeTop(_ id: Int) async {
        let placed = items.filter { $0.placed == true && $0.id != id }.map(\.id)
        await save([id] + placed)
        filter = 0
    }

    var body: some View {
        NavigationStack {
            List {
                Segmented(options: ["#1 queue", "reminders"], selection: $filter)
                    .listRowBackground(Theme.bg).listRowSeparator(.hidden)
                if loading && items.isEmpty {
                    LoadingBars(rows: 6).listRowBackground(Color.clear)
                } else if shown.isEmpty {
                    Text(filter == 0
                         ? "nothing from your vault, iCollege, calendar or email right now. hold a reminder to make it #1."
                         : "no open reminders.")
                        .font(.geist(size: 13)).foregroundStyle(Theme.secondary).listRowBackground(Theme.bg)
                }
                ForEach(shown) { t in
                    row(t, top: t.id == topId)
                        .contextMenu {
                            if t.source == "reminders" {
                                Button("make it #1", systemImage: "arrow.up.to.line") { Task { await makeTop(t.id) } }
                            }
                        }
                }
                // the #1 queue can be dragged; reminders get "make it #1" from a long press instead
                .onMove(perform: filter == 0 ? move : nil)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Theme.bg)
            .navigationTitle("queue")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("back to auto") { Task { await reset() } }.font(.geist(size: 14))
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("done") { dismiss() }.font(.geist(size: 14, weight: .medium))
                }
            }
            .task { await load() }
        }
    }

    private func row(_ t: RankedTask, top: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                if top {
                    Text("#1").font(.geist(size: 11, weight: .medium)).foregroundStyle(Theme.accent)
                }
                Text(t.title).font(.geist(size: 15, weight: top ? .medium : .regular))
                    .foregroundStyle(Theme.title).lineLimit(2)
            }
            HStack(spacing: 6) {
                Text(Self.label(t.source)).font(.geist(size: 10.5))
                    .foregroundStyle(Theme.secondary)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Capsule().fill(Theme.card2))
                if t.placed == true { Image(systemName: "hand.point.up.left").font(.system(size: 10)).foregroundStyle(Theme.tertiary) }
                if let r = t.aiReason { Text(r).font(.geist(size: 11.5)).foregroundStyle(Theme.tertiary).lineLimit(1) }
            }
        }
        .padding(.vertical, 4)
        .listRowBackground(Theme.bg)
        .accessibilityElement(children: .combine)
    }

    static func label(_ source: String) -> String {
        ["obsidian": "vault", "reminders": "reminders", "icollege": "iCollege", "gmail": "email",
         "google_calendar": "calendar", "manual": "added"][source] ?? source
    }

    private func load() async {
        loading = true
        defer { loading = false }
        guard let c = state.client,
              let t: Today = try? await c.get("/today", query: [URLQueryItem(name: "limit", value: "500")]) else { return }
        items = t.ranked
        topId = t.topTask?.id
    }

    private func save(_ ids: [Int]) async {
        guard let c = state.client else { return }
        try? await c.send("PUT", "/queue", json: ["ids": ids])
        await state.refresh()  // the new top is the #1 on today and the widget
        await load()
    }

    private func reset() async {
        guard let c = state.client else { return }
        try? await c.send("DELETE", "/queue")
        await state.refresh()
        await load()
    }
}
