import SwiftUI

enum MoneyTab: String, CaseIterable, Identifiable {
    case overview, activity, goals
    var id: String { rawValue }
}

/// Money: overview (the 30 day spend against the 30 before, bills, categories), activity (by day),
/// and goals (what's left this month, budgets, savings goals).
struct MoneyView: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                ScreenHeader(title: "Money") {
                    Text(monthName()).font(.geist(size: 15)).foregroundStyle(Theme.secondary).padding(.top, -6)
                } trailing: {
                    ThemeToggle()
                }
                Segmented(options: MoneyTab.allCases.map(\.rawValue),
                          selection: Binding(get: { MoneyTab.allCases.firstIndex(of: state.moneyTab) ?? 0 },
                                             set: { state.moneyTab = MoneyTab.allCases[$0] }))
                Group {
                    switch state.moneyTab {
                    case .overview: MoneyOverviewView()
                    case .activity: ActivityView()
                    case .goals: GoalsView()
                    }
                }
                .transition(.opacity)
                .id(state.moneyTab)
                if let p = state.problem, state.summary != nil { Text(p).font(.geist(size: 12)).foregroundStyle(Theme.tertiary) }
            }
            .page()
        }
        .scrollDismissesKeyboard(.interactively)
        .refreshable { await state.loadAllMoney() }
        .task { await state.loadAllMoney() }
    }
}

private func monthName() -> String {
    let f = DateFormatter(); f.dateFormat = "MMMM"; return f.string(from: Date()).lowercased()
}

// MARK: overview

struct MoneyOverviewView: View {
    @EnvironmentObject var state: AppState
    @AppStorage("subs.hidden") private var hiddenRaw = ""  // merchants you said aren't subscriptions
    private var hidden: Set<String> { Set(hiddenRaw.split(separator: "\n").map(String.init)) }

    var body: some View {
        if let s = state.summary {
            let cum = s.daily.map(\.cumulativeSpendCents), days = state.spendDays
            let split = days > 0 ? periodSplit(cum, days: days) : (now: allTime(cum), before: [Int]())
            VStack(alignment: .leading, spacing: 8) {
                hero(split, axis: axis(s, days)).reveal(0)
                categories(s).reveal(1)
                if let f = state.flow {
                    IncomeVsSpend(flow: f, days: state.spendDays).id(state.spendDays).reveal(2)
                    if !f.frequent.isEmpty { frequent(f.frequent).reveal(3) }
                    if !f.largest.isEmpty { largest(f.largest).reveal(3) }
                }
                if let r = state.recurring, !r.items.isEmpty { bills(r).reveal(4) }
            }
        } else {
            Text(state.waitingText).font(.geist(size: 13)).foregroundStyle(Theme.secondary).padding(.top, 8)
        }
    }

    private func hero(_ split: (now: [Int], before: [Int]), axis: [String]) -> some View {
        let spent = split.now.last ?? 0, before = split.before.last, days = state.spendDays
        let span = days == 7 ? "7 days" : days == 90 ? "3 months" : "30 days"
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                sectionLabel(days == 0 ? "spent, all time" : "spent, last \(span)")
                Spacer()
                RangePicker(days: Binding(get: { state.spendDays }, set: { d in
                    withAnimation(Theme.spring) { state.spendDays = d }
                    Task { await state.loadSpend() }
                }))
            }
            Text(dollars(spent)).font(.geist(size: 46, weight: .light)).tracking(-2).monospacedDigit()
                .foregroundStyle(Theme.title).contentTransition(.numericText())
            if let before, days > 0 {
                let d = before - spent
                Text(d >= 0 ? "\(dollars(d)) less than the \(span) before" : "\(dollars(-d)) more than the \(span) before")
                    .font(.geist(size: 13)).foregroundStyle(d >= 0 ? Theme.secondary : Theme.accent)
            } else if days == 0 {
                Text("since \(axis.first ?? "your first sync")").font(.geist(size: 13)).foregroundStyle(Theme.secondary)
            }
            SpendChart(now: split.now, before: split.before).frame(height: 144).padding(.top, 8)
            HStack(alignment: .firstTextBaseline) {
                ForEach(Array(axis.enumerated()), id: \.offset) { _, a in Text(a); Spacer(minLength: 0) }
                Text("today")
            }
            .font(.geist(size: 10.5)).monospacedDigit().lineLimit(1).foregroundStyle(Theme.tertiary).padding(.top, -2)
            if !split.before.isEmpty {
                HStack(spacing: 12) {
                    HStack(spacing: 5) { Capsule().fill(Theme.title).frame(width: 12, height: 2); Text("now") }
                    HStack(spacing: 5) {
                        Line().stroke(Theme.tertiary, style: StrokeStyle(lineWidth: 1.5, dash: [3, 4])).frame(width: 12, height: 1.5)
                        Text("the \(span) before")
                    }
                }
                .font(.geist(size: 12)).foregroundStyle(Theme.tertiary).padding(.top, 2)
            }
        }
        .padding(.horizontal, 2).padding(.top, 6).padding(.bottom, 4)
    }

    /// All time starts at the first day anything was spent.
    private func allTime(_ cum: [Int]) -> [Int] {
        Array(cum.drop { $0 == 0 })
    }

    /// Six evenly spaced date labels under the chart; "today" makes the seventh.
    private func axis(_ s: MoneySummary, _ days: Int) -> [String] {
        if days > 0 { return (0..<6).map { axisDay(-(days - 1) + $0 * (days - 1) / 6) } }
        let pts = s.daily.drop { $0.cumulativeSpendCents == 0 }.map(\.date)
        guard !pts.isEmpty else { return [] }
        return (0..<6).map { shortDue(pts[$0 * (pts.count - 1) / 6]) }
    }

    private func axisDay(_ off: Int) -> String {
        let f = DateFormatter(); f.dateFormat = "MMM d"
        return f.string(from: Calendar.current.date(byAdding: .day, value: off, to: Date()) ?? Date()).lowercased()
    }

    private var rangeName: String {
        [7: "this week", 30: "last 30 days", 90: "last 3 months"][state.spendDays] ?? "all time"
    }

    /// "18x marta, average $2.50": the places you go back to most.
    private func frequent(_ items: [FrequentSpend]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            cardHead("frequent spend", rangeName).frame(minHeight: 40)
            ForEach(Array(items.enumerated()), id: \.element.id) { i, f in
                ListRow(first: i == 0) {
                    Text("\(f.count)x").font(.geist(size: 12)).monospacedDigit().foregroundStyle(Theme.secondary)
                        .frame(width: 38, height: 38).background(Circle().fill(Theme.card2))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(f.merchant.lowercased()).font(.geist(size: 15.5)).foregroundStyle(Theme.title).lineLimit(1)
                        Text("average \(dollarsAndCents(f.averageCents))").font(.geist(size: 12)).foregroundStyle(Theme.tertiary)
                    }
                    Spacer(minLength: 0)
                    Text(dollars(f.totalCents)).font(.geist(size: 15.5)).monospacedDigit().foregroundStyle(Theme.title)
                }
            }
        }
        .card(padding: EdgeInsets(top: 4, leading: 16, bottom: 6, trailing: 16))
    }

    private func largest(_ items: [LargePurchase]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            cardHead("largest purchases", rangeName).frame(minHeight: 40)
            ForEach(Array(items.enumerated()), id: \.element.id) { i, p in
                ListRow(first: i == 0) {
                    Tile(merchant: p.merchant, symbol: categoryIcon(p.category))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(p.merchant.lowercased()).font(.geist(size: 15.5)).foregroundStyle(Theme.title).lineLimit(1)
                        Text(shortDue(p.date) + " · " + categoryLabel(p.category ?? "other")).font(.geist(size: 12)).foregroundStyle(Theme.tertiary)
                    }
                    Spacer(minLength: 0)
                    Text(dollarsAndCents(p.amountCents)).font(.geist(size: 15.5)).monospacedDigit().foregroundStyle(Theme.title)
                }
            }
        }
        .card(padding: EdgeInsets(top: 4, leading: 16, bottom: 6, trailing: 16))
    }

    private func bills(_ r: Recurring) -> some View {
        let next = r.items.filter { daysLeft($0.nextDate) <= 31 && !hidden.contains($0.merchant.lowercased()) }
            .sorted { $0.nextDate < $1.nextDate }
        return VStack(alignment: .leading, spacing: 0) {
            cardHead("subscriptions", "\(dollarsAndCents(next.map(\.amountCents).reduce(0, +))) a month").frame(minHeight: 40)
            ForEach(Array(next.enumerated()), id: \.element.id) { i, b in
                let n = daysLeft(b.nextDate)
                ListRow(first: i == 0) {
                    Tile(merchant: b.merchant, logo: b.logoUrl, symbol: categoryIcon(b.category))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(b.merchant.lowercased()).font(.geist(size: 15.5)).foregroundStyle(Theme.title).lineLimit(1)
                        Text(n <= 3 ? (n == 0 ? "today" : "in \(n) day\(n == 1 ? "" : "s")") : shortDue(b.nextDate))
                            .font(.geist(size: 12)).foregroundStyle(n <= 3 ? Theme.accent : Theme.tertiary)
                    }
                    Spacer(minLength: 0)
                    Text(dollarsAndCents(b.amountCents)).font(.geist(size: 15.5)).monospacedDigit().foregroundStyle(Theme.title)
                }
                .contentShape(Rectangle())
                .contextMenu {
                    Button("not a subscription", systemImage: "eye.slash") {
                        withAnimation(Theme.spring) { hiddenRaw = (hidden.union([b.merchant.lowercased()])).sorted().joined(separator: "\n") }
                    }
                }
            }
            if next.isEmpty { Text("none found.").font(.geist(size: 13)).foregroundStyle(Theme.secondary).padding(.bottom, 10) }
        }
        .card(padding: EdgeInsets(top: 4, leading: 16, bottom: 6, trailing: 16))
    }

    private func categories(_ s: MoneySummary) -> some View {
        let cats = s.categories.sorted { $0.spendCents > $1.spendCents }.prefix(6)
        let total = s.categories.map(\.spendCents).reduce(0, +), top = max(cats.first?.spendCents ?? 1, 1)
        return VStack(alignment: .leading, spacing: 0) {
            cardHead("where it went", dollars(total)).frame(minHeight: 40)
            if cats.isEmpty {
                Text("nothing spent yet.").font(.geist(size: 13)).foregroundStyle(Theme.secondary).padding(.bottom, 10)
            }
            ForEach(Array(cats.enumerated()), id: \.element.id) { i, c in
                ListRow(first: i == 0) {
                    Tile(symbol: categoryIcon(c.category))
                    VStack(alignment: .leading, spacing: 6) {
                        Text(categoryLabel(c.category)).font(.geist(size: 15.5)).foregroundStyle(Theme.title).lineLimit(1)
                        Bar(fraction: Double(c.spendCents) / Double(top), strong: true, height: 3)
                    }
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(dollars(c.spendCents)).font(.geist(size: 15.5)).monospacedDigit().foregroundStyle(Theme.title)
                        Text("\(Int((Double(c.spendCents) / Double(max(total, 1)) * 100).rounded()))%").font(.geist(size: 12)).monospacedDigit().foregroundStyle(Theme.tertiary)
                    }
                    .frame(minWidth: 60, alignment: .trailing)
                }
            }
        }
        .card(padding: EdgeInsets(top: 4, leading: 16, bottom: 6, trailing: 16))
    }
}

/// Cumulative spend, edge to edge: this period as a filled line, the one before dashed under it.
/// $450, $1.2k, $12k: short enough to sit on the chart.
func axisDollars(_ cents: Int) -> String {
    let d = Double(cents) / 100
    if d >= 1000 { return "$" + String(format: d >= 10_000 ? "%.0fk" : "%.1fk", d / 1000).replacingOccurrences(of: ".0k", with: "k") }
    return "$\(Int(d.rounded()))"
}

struct SpendChart: View {
    let now: [Int]
    let before: [Int]
    @State private var drawn: CGFloat = 0

    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height - 12
            let top = Double(max((now + before).max() ?? 1, 1)) * 1.06
            let span = max(max(now.count, before.count) - 1, 1)
            let pt = { (i: Int, v: Int) in CGPoint(x: w * CGFloat(i) / CGFloat(span), y: 6 + h - h * CGFloat(Double(v) / top)) }
            let line = { (xs: [Int]) -> Path in
                var p = Path()
                for (i, v) in xs.enumerated() { i == 0 ? p.move(to: pt(i, v)) : p.addLine(to: pt(i, v)) }
                return p
            }
            ZStack(alignment: .topLeading) {
                Path { p in p.move(to: CGPoint(x: 0, y: 6 + h)); p.addLine(to: CGPoint(x: w, y: 6 + h)) }.stroke(Theme.hair, lineWidth: 1)
                line(before).stroke(Theme.tertiary, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [3, 4]))
                if now.count > 1 {
                    var fill = line(now)
                    let _ = fill.addLine(to: pt(now.count - 1, 0)); let _ = fill.addLine(to: pt(0, 0))
                    fill.fill(LinearGradient(colors: [Theme.title.opacity(0.14), Theme.title.opacity(0)], startPoint: .top, endPoint: .bottom))
                        .opacity(Double(drawn))
                    line(now).trim(from: 0, to: drawn).stroke(Theme.title, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    let end = pt(now.count - 1, now.last ?? 0)
                    Circle().fill(Theme.title).overlay(Circle().stroke(Theme.bg, lineWidth: 2.5)).frame(width: 9, height: 9)
                        .position(end).opacity(Double(drawn))
                }
                // y axis: the most spent, half of it, and 0, with gridlines
                ForEach([1.0, 0.5, 0.0], id: \.self) { f in
                    let v = Int(top / 1.06 * f), y = 6 + h - h * CGFloat(Double(v) / top)
                    if f > 0 {
                        Path { p in p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: w, y: y)) }
                            .stroke(Theme.hair, style: StrokeStyle(lineWidth: 1, dash: [2, 4]))
                    }
                    Text(axisDollars(v)).font(.geist(size: 10.5)).monospacedDigit().foregroundStyle(Theme.tertiary)
                        .fixedSize().frame(width: 44, alignment: .leading).position(x: 22, y: y - 8)
                }
            }
        }
        .accessibilityElement().accessibilityLabel("cumulative spending, last 30 days against the 30 before")
        .onAppear { withAnimation(.easeOut(duration: 1.4)) { drawn = 1 } }
    }
}

struct Line: Shape {
    func path(in r: CGRect) -> Path { Path { p in p.move(to: CGPoint(x: 0, y: r.midY)); p.addLine(to: CGPoint(x: r.maxX, y: r.midY)) } }
}

/// A 4 point bar on the track, with an optional tick (where you should be by now).
struct Bar: View {
    let fraction: Double
    let strong: Bool
    var tint: Color?
    var tick: Double?
    var height: CGFloat = 4
    var gold = false  // a full savings goal: gold with a light sweeping across it
    @State private var shown = false
    @State private var sweep = false
    @State private var shine = false
    static let goldTint = Theme.pair(Theme.hex(0xe8c766), Theme.hex(0x9a7a12))
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.track)
                Capsule().fill(gold ? Self.goldTint : tint ?? (strong ? Theme.goal : Theme.goal2))
                    .frame(width: geo.size.width * (shown ? min(max(fraction, 0), 1) : 0))
                    .overlay {
                        // a quick white shine running across, on top of the breathing glow
                        if gold {
                            LinearGradient(colors: [.clear, .white.opacity(0.8), .clear], startPoint: .leading, endPoint: .trailing)
                                .frame(width: geo.size.width * 0.3)
                                .offset(x: shine ? geo.size.width : -geo.size.width)
                                .onAppear { withAnimation(.easeInOut(duration: 0.9).delay(1.1).repeatForever(autoreverses: false)) { shine = true } }
                        }
                    }
                    .clipShape(Capsule())
                    // a gold glow that breathes
                    .brightness(gold && sweep ? 0.12 : 0)
                    .shadow(color: gold ? Self.goldTint.opacity(sweep ? 0.9 : 0.35) : .clear, radius: sweep ? 7 : 3)
                    .onAppear { withAnimation(.easeInOut(duration: 1.2).delay(1.1).repeatForever(autoreverses: true)) { sweep = true } }
                if let tick {
                    Rectangle().fill(Theme.accent).frame(width: 1.5).offset(x: geo.size.width * min(max(tick, 0), 1))
                }
            }
            .clipShape(Capsule().inset(by: gold ? -10 : 0))  // room for the glow
        }
        .frame(height: height)
        .animation(.easeOut(duration: 1.1), value: fraction)
        .onAppear { withAnimation(.easeOut(duration: 1.1).delay(0.1)) { shown = true } }
    }
}




struct BudgetSheet: View {
    @EnvironmentObject var state: AppState
    @Environment(\.dismiss) private var dismiss
    let existing: BudgetGoal?
    let categories: [String]
    @State private var category = "TOTAL"
    @State private var amount = ""
    @FocusState private var amountFocused: Bool

    private var cents: Int? { Int(amount.filter(\.isNumber)).flatMap { $0 > 0 ? $0 * 100 : nil } }

    private var choices: [String] {
        let common = ["FOOD_AND_DRINK", "GENERAL_MERCHANDISE", "TRANSPORTATION", "ENTERTAINMENT", "PERSONAL_CARE",
                      "GENERAL_SERVICES", "RENT_AND_UTILITIES", "TRAVEL", "MEDICAL", "HOME_IMPROVEMENT", "BANK_FEES"]
        var seen = Set<String>(), out = ["TOTAL"]
        for c in categories + common where !seen.contains(c) { seen.insert(c); out.append(c) }
        return out
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            sheetTitle(existing == nil ? "New goal" : "Edit goal")
            if existing == nil {
                Picker("", selection: $category) {
                    ForEach(choices, id: \.self) { Text(categoryLabel($0)).tag($0) }
                }.pickerStyle(.menu).tint(Theme.ink).padding(.leading, -12)
            } else {
                Text(categoryLabel(existing!.category)).font(.system(size: 18)).foregroundStyle(Theme.body)
            }
            sectionLabel("limit per month, in dollars")
            TextField("500", text: $amount).font(.geist(size: 22)).foregroundStyle(Theme.title)
                #if os(iOS)
                .keyboardType(.numberPad)
                #endif
                .focused($amountFocused)
                .padding(.horizontal, 18).frame(minHeight: 48).glass(Capsule())
            HStack(spacing: 10) {
                PillButton(label: "save", primary: true, enabled: cents != nil, feedback: .success) {
                    guard let c = cents else { return }
                    let cat = existing?.category ?? category
                    dismiss(); Task { await state.saveBudget(cat, cents: c) }
                }
                if let e = existing {
                    PillButton(label: "delete goal", feedback: .warning) { dismiss(); Task { await state.deleteBudget(e.category) } }
                }
            }
            Spacer()
        }
        .padding(24).padding(.top, 8).frame(maxWidth: .infinity, alignment: .leading)
        .sheetChrome([.medium, .large])
        .onAppear {
            if let e = existing { amount = String(e.limitCents / 100) }
            amountFocused = true
        }
    }
}

/// Long press a savings goal to change its target.
struct GoalTargetSheet: View {
    @EnvironmentObject var state: AppState
    @Environment(\.dismiss) private var dismiss
    let goal: MoneyGoal
    @State private var amount = ""
    @FocusState private var focused: Bool

    private var cents: Int? { Int(amount.filter(\.isNumber)).flatMap { $0 > 0 ? $0 * 100 : nil } }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            sheetTitle("Edit goal")
            Text(goal.name).font(.system(size: 18)).foregroundStyle(Theme.body)
            sectionLabel("target, in dollars")
            TextField("1000", text: $amount).font(.geist(size: 22)).foregroundStyle(Theme.title)
                #if os(iOS)
                .keyboardType(.numberPad)
                #endif
                .focused($focused)
                .padding(.horizontal, 18).frame(minHeight: 48).glass(Capsule())
            PillButton(label: "save", primary: true, enabled: cents != nil, feedback: .success) {
                guard let c = cents else { return }
                dismiss(); Task { await state.saveMoneyGoalTarget(goal, cents: c) }
            }
            Spacer()
        }
        .padding(24).padding(.top, 8).frame(maxWidth: .infinity, alignment: .leading)
        .sheetChrome([.medium, .large])
        .onAppear { amount = String(goal.targetCents / 100); focused = true }
    }
}

// MARK: banks and holdings

struct BanksView: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            if let h = state.summary?.holdings { netWorthCard(h).reveal(0) }
            if let accts = state.banks?.accounts, !accts.isEmpty {
                ForEach(Array(groupBanks(accts).enumerated()), id: \.element.bank) { i, g in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(g.bank.lowercased()).font(.geist(size: 17)).foregroundStyle(Theme.title)
                            Spacer()
                            Text(dollars(g.totalCents)).font(.geist(size: 17)).monospacedDigit().foregroundStyle(Theme.title)
                        }.padding(.bottom, 4)
                        ForEach(g.accounts) { a in row(a) }
                    }
                    .padding(18)
                    .glass(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .reveal(i + 1)
                }
            } else {
                Text("no bank connected yet.").font(.geist(size: 14.5)).foregroundStyle(Theme.secondary)
            }
        }
    }

    private static let shades: [Color] = [Theme.ink, Theme.gray(0.71), Theme.gray(0.42)]

    private func netWorthCard(_ h: Holdings) -> some View {
        let sh = holdingShares(h)
        let parts: [(String, Int, Double)] = [("cash", h.cashCents, sh.cash), ("savings", h.savingsCents, sh.savings), ("invested", h.investedCents, sh.invested)]
        return VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                sectionLabel("net worth")
                Text(dollars(h.netCents)).font(.geist(size: 34, weight: .light)).monospacedDigit()
                    .foregroundStyle(Theme.title).contentTransition(.numericText())
            }
            ShareBar(fractions: parts.map(\.2), colors: Self.shades)
            HStack(spacing: 0) {
                ForEach(Array(parts.enumerated()), id: \.offset) { i, p in
                    HStack(spacing: 5) {
                        Circle().fill(Self.shades[i]).frame(width: 7, height: 7)
                        Text("\(p.0) \(dollars(p.1))").font(.geist(size: 12)).monospacedDigit().foregroundStyle(Theme.secondary)
                            .lineLimit(1).minimumScaleFactor(0.8)
                    }.frame(maxWidth: .infinity, alignment: i == 0 ? .leading : (i == 2 ? .trailing : .center))
                }
            }
            if h.creditOwedCents > 0 || h.loansOwedCents > 0 {
                Divider().overlay(Theme.line)
                if h.creditOwedCents > 0 { owed("owed on cards", h.creditOwedCents) }
                if h.loansOwedCents > 0 { owed("owed on loans", h.loansOwedCents) }
            }
        }
        .padding(18)
        .glass(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func owed(_ label: String, _ cents: Int) -> some View {
        HStack {
            Text(label).font(.geist(size: 12.5)).foregroundStyle(Theme.secondary)
            Spacer()
            Text(dollars(-cents)).font(.geist(size: 13.5)).monospacedDigit().foregroundStyle(Theme.title)
        }
    }

    private func row(_ a: BankAccountInfo) -> some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 3) {
                Text(a.nickname.lowercased()).font(.geist(size: 15)).foregroundStyle(a.enabled ? Theme.title : Theme.tertiary)
                Text("\(accountKindLabel(a)) · \(a.mask)" + (isOwed(a) ? " · owed" : ""))
                    .font(.geist(size: 12.5)).foregroundStyle(Theme.secondary)
            }
            Spacer()
            Text(a.balanceCents.map(dollars) ?? "-").font(.geist(size: 15)).monospacedDigit().foregroundStyle(a.enabled ? Theme.title : Theme.tertiary)
            Toggle("", isOn: Binding(get: { a.enabled }, set: { v in Task { await state.setAccount(a.id, enabled: v) } }))
                .labelsHidden().tint(Theme.toggle).frame(width: 52)
        }.frame(minHeight: 44)
    }
}

/// One rounded bar split into shares, grows in from the left.
struct ShareBar: View {
    let fractions: [Double]
    let colors: [Color]
    @State private var shown = false

    var body: some View {
        GeometryReader { geo in
            HStack(spacing: 2) {
                ForEach(Array(fractions.enumerated()), id: \.offset) { i, f in
                    if f > 0 {
                        Rectangle().fill(colors[i % colors.count])
                            .frame(width: max(2, (geo.size.width - 4) * f * (shown ? 1 : 0)))
                    }
                }
                Spacer(minLength: 0)
            }
            .background(Theme.raised)
            .clipShape(Capsule())
        }
        .frame(height: 10)
        .onAppear { withAnimation(Theme.spring.delay(0.1)) { shown = true } }
    }
}


// MARK: activity (the plain transaction list)

struct ActivityView: View {
    @EnvironmentObject var state: AppState
    @State private var bank: String?
    @State private var showBanks = false

    private var banks: [String] {
        var seen: [String] = []
        for t in state.page?.transactions ?? [] where !seen.contains(t.bank) { seen.append(t.bank) }
        return seen
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    chip("all banks", on: bank == nil) { bank = nil }
                    ForEach(banks, id: \.self) { b in chip(b.lowercased(), on: bank == b) { bank = b } }
                    chip("manage", on: false) { showBanks = true }
                }
            }
            .sensoryFeedback(.selection, trigger: bank)
            balanceCard
            if let note = state.page?.note { Text(note).font(.geist(size: 12)).foregroundStyle(Theme.tertiary) }
            if let page = state.page {
                let shown = page.transactions.filter { (bank == nil || $0.bank == bank) && inRange($0) }
                if shown.isEmpty { Text("nothing here yet.").font(.geist(size: 13)).foregroundStyle(Theme.secondary) }
                ForEach(Array(groupByDay(shown, now: Date()).enumerated()), id: \.element.heading) { i, g in
                    VStack(alignment: .leading, spacing: 0) {
                        sectionLabel(g.heading).frame(minHeight: 36)
                        ForEach(Array(g.items.enumerated()), id: \.element.id) { j, t in
                            ListRow(first: j == 0) {
                                Tile(merchant: t.merchant, logo: t.logoUrl, symbol: categoryIcon(t.category))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(t.merchant.lowercased()).font(.geist(size: 15.5)).foregroundStyle(Theme.title).lineLimit(1)
                                    Text(subline(t)).font(.geist(size: 12)).foregroundStyle(Theme.tertiary).lineLimit(1)
                                }
                                Spacer(minLength: 0)
                                Text(amount(t)).font(.geist(size: 15.5, weight: t.direction == "in" ? .medium : .regular)).monospacedDigit()
                                    .foregroundStyle(Theme.title)
                            }
                        }
                    }
                    .card(padding: EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                    .reveal(i)
                }
            } else {
                Text(state.waitingText).font(.geist(size: 13)).foregroundStyle(Theme.secondary)
            }
        }
        .sheet(isPresented: $showBanks) { BanksSheet().environmentObject(state) }
    }

    @State private var days = 30

    private func inRange(_ t: Txn) -> Bool {
        guard days > 0, let d = dueDate(t.date) else { return true }
        return d > Calendar.current.date(byAdding: .day, value: -days, to: Date())!
    }

    /// The picked bank's balance (owed shows negative), plus what went out of it in the range.
    /// ponytail: spend counts only the loaded page (last 100 txns), a server total if "all" runs short
    private var balanceCard: some View {
        let groups = groupBanks(state.banks?.accounts ?? []).filter { bank == nil || $0.bank == bank }
        let spent = (state.page?.transactions ?? [])
            .filter { (bank == nil || $0.bank == bank) && $0.direction == "out" && inRange($0) }
            .compactMap { Double($0.amount.filter { $0.isNumber || $0 == "." }) }
            .reduce(0, +)
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                sectionLabel(bank.map { "\($0.lowercased()) balance" } ?? "all banks")
                Spacer()
                RangePicker(days: $days)
            }
            Text(dollars(groups.map(\.totalCents).reduce(0, +))).font(.geist(size: 34, weight: .light)).monospacedDigit()
                .foregroundStyle(Theme.title).contentTransition(.numericText())
            Text("\(dollars(Int(spent * 100))) spent " + (days == 0 ? "all time" : "last \(days) days"))
                .font(.geist(size: 12)).monospacedDigit().foregroundStyle(Theme.tertiary)
        }
        .card(padding: EdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 16))
    }

    private func chip(_ text: String, on: Bool, _ tap: @escaping () -> Void) -> some View {
        Button { withAnimation(Theme.spring) { tap() } } label: { Chip(text: text).opacity(on ? 1 : 0.6) }
            .buttonStyle(PressStyle()).accessibilityAddTraits(on ? .isSelected : [])
    }

    private func amount(_ t: Txn) -> String {
        let a = t.amount.hasPrefix("+") ? String(t.amount.dropFirst()) : t.amount
        return (t.direction == "in" ? "+$" : "$") + a
    }

    private func subline(_ t: Txn) -> String {
        var parts = [t.bank.lowercased()]
        if let c = t.category { parts.append(categoryLabel(c)) }
        if t.pending { parts.append("pending") }
        return parts.joined(separator: " · ")
    }
}

struct BanksSheet: View {
    @EnvironmentObject var state: AppState
    var body: some View {
        ScrollView {
        VStack(alignment: .leading, spacing: 18) {
            sheetTitle("Banks")
            BanksView()
            sectionLabel("count in totals")
            if let accts = state.banks?.accounts, !accts.isEmpty {
                ForEach(accts) { a in
                    Toggle(isOn: Binding(get: { a.enabled }, set: { v in Task { await state.setAccount(a.id, enabled: v) } })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(a.nickname.lowercased()).font(.geist(size: 16)).foregroundStyle(Theme.title)
                            Text("\(a.bank) · \(a.mask)").font(.geist(size: 12.5)).foregroundStyle(Theme.secondary)
                        }
                    }.tint(Theme.toggle).frame(minHeight: 44)
                }
            } else {
                Text("no bank connected yet.").font(.geist(size: 14.5)).foregroundStyle(Theme.secondary)
            }
        }
        .padding(24).padding(.top, 8).frame(maxWidth: .infinity, alignment: .leading)
        }
        .sheetChrome()
    }
}

// MARK: goals

private func dueDate(_ s: String) -> Date? {
    let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
    return f.date(from: s)
}

private func daysLeft(_ due: String) -> Int {
    guard let d = dueDate(due) else { return 0 }
    let cal = Calendar.current
    return max(cal.dateComponents([.day], from: cal.startOfDay(for: Date()), to: d).day ?? 0, 0)
}


private func shortDue(_ due: String) -> String {
    guard let d = dueDate(due) else { return due }
    let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "MMM d"
    return f.string(from: d).lowercased()
}


struct GoalsView: View {
    @EnvironmentObject var state: AppState
    @State private var editing: BudgetGoal?
    @State private var adding = false
    @State private var season: Int?  // nil: the nearest season that hasn't ended

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let t = total { gauge(t).reveal(0) }
            budgets.reveal(1)
            savings.reveal(2)
        }
        .sheet(item: $editing) { g in BudgetSheet(existing: g, categories: cats).environmentObject(state) }
        .sheet(isPresented: $adding) { BudgetSheet(existing: nil, categories: cats).environmentObject(state) }
        .sheet(item: $editingGoal) { g in GoalTargetSheet(goal: g).environmentObject(state) }
    }
    @State private var editingGoal: MoneyGoal?
    @State private var confirmPaid: MoneyGoal?
    @AppStorage("cardsPaidOwed") private var paidOwed = -1
    private let goalHit = Bar.goldTint  // soft gold
    private let goalBehind = Theme.pair(Theme.hex(0xa9b7cc), Theme.hex(0x4a5a72))  // muted slate

    private var cats: [String] { state.summary?.categories.map(\.category) ?? [] }
    /// The overall budget: the TOTAL one if set, else every category added up.
    private var total: BudgetGoal? {
        if let t = state.budgets.first(where: { $0.category == "TOTAL" }) { return t }
        guard !state.budgets.isEmpty else { return nil }
        return BudgetGoal(category: "TOTAL", limitCents: state.budgets.map(\.limitCents).reduce(0, +),
                          // everything spent this month, not just the budgeted categories
                          spentCents: state.summary?.thisMonth.spendCents ?? state.budgets.map(\.spentCents).reduce(0, +))
    }

    private func gauge(_ t: BudgetGoal) -> some View {
        let left = t.limitCents - t.spentCents
        let cal = Calendar.current
        let days = (cal.range(of: .day, in: .month, for: Date())?.count ?? 30) - cal.component(.day, from: Date()) + 1
        return VStack(spacing: 0) {
            ZStack(alignment: .bottom) {
                ArcGauge(fraction: Double(t.spentCents) / Double(max(t.limitCents, 1)), over: left < 0).frame(width: 230, height: 120)
                VStack(spacing: 2) {
                    Text(dollars(abs(left))).font(.geist(size: 36)).tracking(-1).monospacedDigit()
                        .foregroundStyle(left < 0 ? Theme.accent : Theme.title).contentTransition(.numericText())
                    Text(left < 0 ? "over budget in \(monthName())" : "left to spend in \(monthName())").font(.geist(size: 12)).foregroundStyle(Theme.tertiary)
                }
                .padding(.bottom, 4)
            }
            HStack {
                Text("\(dollars(t.spentCents)) of \(dollars(t.limitCents)) spent")
                Spacer()
                Text("\(days) day\(days == 1 ? "" : "s") left" + (left > 0 ? " · about \(dollars(left / max(days, 1))) a day" : ""))
            }
            .font(.geist(size: 12)).monospacedDigit().foregroundStyle(Theme.tertiary).padding(.top, 18)
            if let owed = state.summary?.holdings.creditOwedCents, owed > 0 {
                Text("\(dollars(owed)) owed on cards, includes last month's buys")
                    .font(.geist(size: 12)).monospacedDigit().foregroundStyle(Theme.tertiary)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .card(padding: EdgeInsets(top: 20, leading: 16, bottom: 14, trailing: 16))
        .accessibilityElement(children: .combine)
    }

    private var budgets: some View {
        let rows = state.budgets.filter { $0.category != "TOTAL" }
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                sectionLabel("budgets")
                Spacer()
                Button { adding = true } label: { Text("+ add").font(.geist(size: 12)).foregroundStyle(Theme.tertiary).frame(minHeight: 40) }
                    .buttonStyle(PressStyle())
            }
            if rows.isEmpty { Text("no budget yet.").font(.geist(size: 13)).foregroundStyle(Theme.secondary).padding(.bottom, 10) }
            ForEach(Array(rows.enumerated()), id: \.element.id) { i, g in
                let left = g.limitCents - g.spentCents
                Button { editing = g } label: {
                    ListRow(first: i == 0) {
                        Tile(symbol: categoryIcon(g.category))
                        VStack(alignment: .leading, spacing: 7) {
                            Text(categoryLabel(g.category)).font(.geist(size: 15.5)).foregroundStyle(Theme.title).lineLimit(1)
                            Bar(fraction: Double(g.spentCents) / Double(max(g.limitCents, 1)), strong: true, tint: left < 0 ? Theme.accent : nil)
                        }
                        VStack(alignment: .trailing, spacing: 1) {
                            Text(left >= 0 ? "\(dollars(left)) left" : "\(dollars(-left)) over").font(.geist(size: 15.5)).monospacedDigit()
                                .foregroundStyle(left >= 0 ? Theme.title : Theme.accent)
                            Text("of \(dollars(g.limitCents))").font(.geist(size: 12)).monospacedDigit().foregroundStyle(Theme.tertiary)
                        }
                        .frame(minWidth: 70, alignment: .trailing)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
            }
        }
        .card(padding: EdgeInsets(top: 4, leading: 16, bottom: 6, trailing: 16))
    }

    /// One season's goals at a time, the stretch goal always on top.
    private var savings: some View {
        let seasons = state.moneyGoals?.seasons ?? []
        let today = dayString(Date())
        let pick = min(season ?? seasons.firstIndex { $0.due >= today } ?? 0, max(seasons.count - 1, 0))
        let goals = (state.moneyGoals?.stretch.map { [$0] } ?? []) + (seasons.indices.contains(pick) ? seasons[pick].goals : [])
        // only this season's account goals, each account once: the stretch, net worth and
        // invested goals overlap the same money, so adding them all inflated the total
        var seen = Set<Int>()
        let saved = (seasons.indices.contains(pick) ? seasons[pick].goals : [])
            .filter { $0.kind == "account" && seen.insert($0.accountId ?? -1).inserted }
            .map(\.currentCents).reduce(0, +)
        return VStack(alignment: .leading, spacing: 0) {
            cardHead("savings goals", goals.isEmpty ? "" : "\(dollars(saved)) saved").frame(minHeight: 40)
            if seasons.count > 1 {
                Segmented(options: seasons.map { "by " + shortDue($0.due) },
                          selection: Binding(get: { pick }, set: { i in withAnimation(Theme.spring) { season = i } }))
                    .padding(.bottom, 6)
            }
            if goals.isEmpty { Text("no goals yet.").font(.geist(size: 13)).foregroundStyle(Theme.secondary).padding(.bottom, 10) }
            ForEach(Array(goals.enumerated()), id: \.element.id) { i, g in
                ListRow(first: i == 0) { goalRow(g) }.padding(.vertical, 6)
                    .contentShape(Rectangle())
                    .onLongPressGesture {
                        if g.kind != "cards_owed" { editingGoal = g } else if !g.met && paidOwed != g.currentCents { confirmPaid = g }
                    }
                    .sensoryFeedback(.impact, trigger: (editingGoal?.id ?? "") + (confirmPaid?.id ?? ""))
                    .confirmationDialog("paid off your cards?", isPresented: Binding(get: { confirmPaid?.id == g.id }, set: { if !$0 { confirmPaid = nil } }),
                                        titleVisibility: .visible) {
                        Button("yes, paid it off") {
                            withAnimation(Theme.spring) { paidOwed = g.currentCents }
                            state.confetti += 1
                            state.celebrate("cards paid off.")
                        }
                    }
            }
        }
        .card(padding: EdgeInsets(top: 4, leading: 16, bottom: 6, trailing: 16))
    }

    @ViewBuilder
    private func goalRow(_ g: MoneyGoal) -> some View {
        let cards = g.kind == "cards_owed"
        let pace = cards || g.met ? nil : goalPace(current: g.currentCents, target: g.targetCents, start: g.start.flatMap(dueDate), due: dueDate(g.due))
        let behind = (pace?.underCents ?? 0) > 0
        // paid by hand: holds until the bank's balance changes, then the real number takes over
        let paid = cards && paidOwed == g.currentCents
        Tile(symbol: goalIcon(g))
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                Text(g.name).font(.geist(size: 15.5)).foregroundStyle(Theme.title).lineLimit(1)
                if g.met && !cards {
                    Label("hit", systemImage: "checkmark.seal.fill").font(.geist(size: 11.5, weight: .medium))
                        .foregroundStyle(goalHit)
                        .padding(.horizontal, 8).padding(.vertical, 2)
                        .background(Capsule().fill(goalHit.opacity(0.16)))
                        .padding(.top, 4)
                }
                if let pace {
                    Text(pace.underCents > 0 ? "behind" : "on track").font(.geist(size: 11.5))
                        .foregroundStyle(behind ? goalBehind : Theme.secondary)
                        .padding(.horizontal, 8).padding(.vertical, 2)
                        .background(Capsule().fill(behind ? goalBehind.opacity(0.16) : Theme.card2))
                }
            }
            Bar(fraction: paid ? 1 : g.fraction, strong: true, tick: behind ? pace?.elapsed : nil, gold: g.met || paid)
            Text(paid ? "paid, waiting on the bank to sync" : g.met ? (cards ? "clear" : "hit") : cards ? "hold once you've paid it off"
                 : "\(dollars(monthlyNeedCents(remaining: g.targetCents - g.currentCents, daysLeft: daysLeft(g.due)))) a month to hit it by \(shortDue(g.due))")
                .font(.geist(size: 12)).monospacedDigit().foregroundStyle(Theme.tertiary)
            if let p = pace, p.underCents > 0 {
                Text("\(dollars(p.underCents)) under today's floor").font(.geist(size: 12, weight: .medium)).foregroundStyle(goalBehind)
            }
        }
        VStack(alignment: .trailing, spacing: 1) {
            Text(dollars(paid ? 0 : g.currentCents) + (cards ? " owed" : "")).font(.geist(size: 15.5)).monospacedDigit().foregroundStyle(Theme.title)
            if !cards { Text("of \(dollars(g.targetCents))").font(.geist(size: 12)).monospacedDigit().foregroundStyle(Theme.tertiary) }
        }
        .frame(maxHeight: .infinity, alignment: .top).padding(.top, 2)
    }

    private func goalIcon(_ g: MoneyGoal) -> String {
        let n = g.name.lowercased()
        if n.contains("travel") || n.contains("trip") || n.contains("japan") { return "line.plane" }
        if n.contains("emergency") { return "line.shield" }
        switch g.kind {
        case "cards_owed": return "creditcard"
        case "income_since", "invested": return "line.roth"
        default: return n.contains("roth") || n.contains("ira") ? "line.roth" : "target"
        }
    }
}

/// Half a ring, filling left to right with what's spent. Orange once it runs over.
struct ArcGauge: View {
    let fraction: Double
    let over: Bool
    @State private var shown = false

    var body: some View {
        GeometryReader { g in
            let r = g.size.width * 0.4, c = CGPoint(x: g.size.width / 2, y: g.size.height * 0.92)  // the preview's 200 by 104 arc
            let arc = Path { p in p.addArc(center: c, radius: r, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false) }
            ZStack {
                arc.stroke(Theme.track, style: StrokeStyle(lineWidth: 12.5, lineCap: .round))
                arc.trim(from: 0, to: shown ? min(max(fraction, 0.001), 1) : 0)
                    .stroke(over ? Theme.accent : Theme.title, style: StrokeStyle(lineWidth: 12.5, lineCap: .round))
            }
        }
        .animation(.easeOut(duration: 1.4), value: fraction)
        .onAppear { withAnimation(.easeOut(duration: 1.4).delay(0.1)) { shown = true } }
    }
}

/// 7d, 30d, all: a small pill toggle with a sliding knob, for the spend chart's range.
struct RangePicker: View {
    @Binding var days: Int
    @Namespace private var knob
    private let options: [(Int, String)] = [(7, "7d"), (30, "30d"), (90, "3m"), (0, "all")]
    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.0) { d, label in
                Button { days = d } label: {
                    Text(label).font(.geist(size: 12.5, weight: .medium)).monospacedDigit()
                        .foregroundStyle(days == d ? Theme.title : Theme.tertiary)
                        .frame(minWidth: 36, minHeight: 28)
                        .background { if days == d { Capsule().fill(Theme.card).matchedGeometryEffect(id: "k", in: knob) } }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain).accessibilityAddTraits(days == d ? .isSelected : [])
            }
        }
        .padding(2).background(Capsule().fill(Theme.card2))
        .sensoryFeedback(.selection, trigger: days)
    }
}

/// Income vs spend, after Rocket Money's Spending screen: each period in its own box, the current
/// one outlined. Tap a box to pick it; income opens its sources, total spend its categories.
struct IncomeVsSpend: View {
    let flow: MoneyFlow
    let days: Int
    @State private var picked: Int?
    @State private var open: Set<String> = []

    var body: some View {
        let ps = flow.periods
        let i = min(picked ?? ps.count - 1, max(ps.count - 1, 0))
        let top = max(ps.map { max($0.incomeCents, $0.spendCents) }.max() ?? 1, 1)
        VStack(alignment: .leading, spacing: 0) {
            cardHead("income vs spend", "by " + ([7: "week", 30: "month", 90: "quarter"][days] ?? "year"))
                .frame(minHeight: 40)
            HStack(spacing: 6) {
                ForEach(Array(ps.enumerated()), id: \.element.id) { k, p in
                    Button { withAnimation(Theme.spring) { picked = k } } label: {
                        VStack(spacing: 8) {
                            HStack(alignment: .bottom, spacing: 4) {
                                bar(p.incomeCents, top, Theme.title)
                                bar(p.spendCents, top, p.spendCents > p.incomeCents ? Theme.accent : Theme.title.opacity(0.32))
                            }
                            .frame(height: 124, alignment: .bottom)
                            Text(p.label).font(.geist(size: 11)).lineLimit(1).minimumScaleFactor(0.8)
                                .foregroundStyle(k == i ? Theme.title : Theme.tertiary)
                        }
                        .frame(maxWidth: .infinity).padding(.top, 10).padding(.bottom, 8)
                        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(k == i ? Theme.card2 : Theme.title.opacity(0.025)))
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(k == i ? Theme.title : Theme.hair, lineWidth: k == i ? 1.5 : 1))
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityLabel("\(p.label): in \(dollars(p.incomeCents)), out \(dollars(p.spendCents))")
                    .accessibilityAddTraits(k == i ? .isSelected : [])
                }
            }
            .padding(.horizontal, -4).padding(.top, 4)
            .sensoryFeedback(.selection, trigger: picked)
            HStack(spacing: 14) {
                legend(Theme.title, "income"); legend(Theme.title.opacity(0.32), "spend")
            }
            .frame(maxWidth: .infinity).padding(.vertical, 10)
            if ps.indices.contains(i) { rows(ps[i]) }
        }
        .card(padding: EdgeInsets(top: 4, leading: 16, bottom: 6, trailing: 16))
    }

    @ViewBuilder
    private func rows(_ p: FlowPeriod) -> some View {
        let net = p.incomeCents - p.spendCents
        expandRow("inc", "↓", "income", nil, dollars(p.incomeCents), Theme.title)
        if open.contains("inc") {
            if p.incomeSources.isEmpty { subRow("no income this period", nil, "") }
            ForEach(p.incomeSources, id: \.name) { subRow($0.name.lowercased(), nil, dollars($0.cents)) }
        }
        expandRow("out", "↑", "total spend", nil, dollars(p.spendCents), Theme.title)
        if open.contains("out") {
            let total = max(p.categories.map(\.cents).reduce(0, +), 1)
            ForEach(p.categories.prefix(6), id: \.category) { c in
                subRow(categoryLabel(c.category), "\(Int((Double(c.cents) / Double(total) * 100).rounded()))% of spend", dollars(c.cents))
            }
        }
        expandRow("net", "=", "net", (net >= 0 ? "kept · " : "more out than in · ") + p.label,
                  (net >= 0 ? "+" : "−") + dollars(abs(net)), net >= 0 ? Theme.title : Theme.accent, info: true)
        if open.contains("net") {
            Text("income minus everything you spent in this period. transfers between your own accounts and card payments don't count, so nothing is counted twice.")
                .font(.geist(size: 12)).foregroundStyle(Theme.secondary).lineSpacing(3)
                .padding(.horizontal, 12).padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.card2))
                .padding(.leading, 50).padding(.bottom, 10)
        }
    }

    private func expandRow(_ key: String, _ glyph: String, _ name: String, _ sub: String?, _ amount: String,
                           _ tint: Color, info: Bool = false) -> some View {
        Button { withAnimation(Theme.spring) { if open.contains(key) { open.remove(key) } else { open.insert(key) } } } label: {
            ListRow(first: key == "inc") {
                Text(glyph).font(.geist(size: 15)).foregroundStyle(Theme.title)
                    .frame(width: 38, height: 38).background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Theme.card2))
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).font(.geist(size: 15.5)).foregroundStyle(Theme.title)
                    if let sub { Text(sub).font(.geist(size: 12)).foregroundStyle(Theme.tertiary) }
                }
                Spacer(minLength: 0)
                Text(amount).font(.geist(size: 15.5)).monospacedDigit().foregroundStyle(tint)
                Image(systemName: info ? "info.circle" : "chevron.right").font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.tertiary)
                    .rotationEffect(.degrees(!info && open.contains(key) ? 90 : 0))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func subRow(_ name: String, _ sub: String?, _ amount: String) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.geist(size: 14)).foregroundStyle(Theme.secondary)
                if let sub { Text(sub).font(.geist(size: 12)).foregroundStyle(Theme.tertiary) }
            }
            Spacer(minLength: 0)
            Text(amount).font(.geist(size: 14)).monospacedDigit().foregroundStyle(Theme.secondary)
        }
        .frame(minHeight: 44).padding(.leading, 50)
        .overlay(alignment: .top) { Rectangle().fill(Theme.hair).frame(height: 0.5).padding(.leading, 50) }
        .transition(.opacity)
    }

    private func bar(_ cents: Int, _ top: Int, _ c: Color) -> some View {
        UnevenRoundedRectangle(topLeadingRadius: 4, bottomLeadingRadius: 2, bottomTrailingRadius: 2, topTrailingRadius: 4, style: .continuous)
            .fill(c).frame(width: 13, height: max(CGFloat(cents) / CGFloat(top) * 124, cents > 0 ? 3 : 1))
    }

    private func legend(_ c: Color, _ t: String) -> some View {
        HStack(spacing: 5) { RoundedRectangle(cornerRadius: 2).fill(c).frame(width: 8, height: 8); Text(t) }
            .font(.geist(size: 12)).foregroundStyle(Theme.tertiary)
    }
}
