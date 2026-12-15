import SwiftUI
import WidgetKit

/// Lock screen and small home screen widget: today's #1 and when it's due.
/// Fetches /today itself with the address and token the app shares through the keychain group.
@main
struct JsWidgets: WidgetBundle {
    var body: some Widget { TopTaskWidget() }
}

struct TopTaskWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TopTask", provider: Provider()) { TopTaskView(entry: $0) }
            .configurationDisplayName("#1 today")
            .description("your top task and when it's due.")
            .supportedFamilies([.accessoryRectangular, .systemSmall])
    }
}

struct Entry: TimelineEntry {
    var date = Date()
    var title: String
    var due: Date?
    var atRisk = false
}

struct Provider: TimelineProvider {
    static let sample = Entry(title: "PHYS 2212 final exam", due: Date().addingTimeInterval(14 * 3600), atRisk: true)

    func placeholder(in context: Context) -> Entry { Self.sample }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) { completion(Self.sample) }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        Task {
            // ponytail: polls every 15 min (iOS may stretch it); the app also forces a reload on each refresh
            let next = Date().addingTimeInterval(15 * 60)
            completion(Timeline(entries: [await fetch()], policy: .after(next)))
        }
    }

    private func fetch() async -> Entry {
        guard let u = Keychain.get("baseURL"), let url = URL(string: u), let token = Keychain.get("token") else {
            return Entry(title: "open js ai to connect", due: nil)
        }
        guard let t: Today = try? await APIClient(baseURL: url, token: token).get("/today") else {
            return Entry(title: "can't reach the agent", due: nil)
        }
        guard let top = t.topTask else { return Entry(title: "nothing due. go deep.", due: nil) }
        return Entry(title: top.title, due: top.dueAt.flatMap(parseISO), atRisk: top.atRisk)
    }
}

private func parseISO(_ s: String) -> Date? {
    let f = ISO8601DateFormatter()
    if let d = f.date(from: s) { return d }
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return f.date(from: s)
}

/// "due tonight 11:59 pm", "due tomorrow 9:00 am", "due fri 5:00 pm".
func dueText(_ d: Date, now: Date = Date()) -> String {
    let cal = Calendar.current, f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = "h:mm a"
    let time = f.string(from: d).lowercased()
    if cal.isDate(d, inSameDayAs: now) { return "due \(cal.component(.hour, from: d) >= 17 ? "tonight" : "today") \(time)" }
    if let tm = cal.date(byAdding: .day, value: 1, to: now), cal.isDate(d, inSameDayAs: tm) { return "due tomorrow \(time)" }
    f.dateFormat = "EEE"
    return "due \(f.string(from: d).lowercased()) \(time)"
}

private let orange = Color(red: 1, green: 0.42, blue: 0.12)

struct TopTaskView: View {
    @Environment(\.widgetFamily) private var family
    let entry: Entry

    var body: some View {
        switch family {
        case .accessoryRectangular: lock
        default: small
        }
    }

    private var label: some View {
        Text("#1 today").font(.custom("Geist", size: 13).weight(.medium)).foregroundStyle(.white)
            .padding(.bottom, 3)
            .overlay(alignment: .bottom) {
                LinearGradient(colors: [.clear, orange, .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(height: 1).padding(.horizontal, -4)
            }
    }

    private var mark: some View {
        Image("Mark").resizable().renderingMode(.template).scaledToFit().frame(width: 24, height: 14)
            .foregroundStyle(.white.opacity(0.85))
    }

    private var lock: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack { label; Spacer(); mark }
            Text(entry.title).font(.custom("Geist", size: 15).weight(.medium))
                .lineLimit(entry.due == nil ? 2 : 1).minimumScaleFactor(0.85)
            if let d = entry.due { Text(dueText(d)).font(.custom("Geist", size: 12)).widgetAccentable() }
        }
        .containerBackground(for: .widget) { AccessoryWidgetBackground() }
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) { label; Spacer(); mark }
            Text(entry.title).font(.custom("Geist", size: 17).weight(.medium)).foregroundStyle(.white).lineLimit(3)
            Spacer(minLength: 0)
            if let d = entry.due {
                // countdown keeps ticking on its own between timeline refreshes
                Text("due in \(d, style: .relative)")
                    .font(.custom("Geist", size: 13)).foregroundStyle(entry.atRisk ? orange : Color(white: 0.76)).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .containerBackground(for: .widget) { Glass() }
    }
}

/// The mock's glass: dark card, soft top sheen, darker on the left. Widgets can't blur the real wallpaper,
/// so this paints the look; iOS's own clear and tinted modes replace it when the user picks them.
private struct Glass: View {
    var body: some View {
        ZStack {
            Color(white: 0.05)
            RadialGradient(colors: [Color(red: 0.27, green: 0.29, blue: 0.47).opacity(0.45), .clear],
                           center: .topLeading, startRadius: 0, endRadius: 220)
            LinearGradient(colors: [.white.opacity(0.09), .white.opacity(0.03), .black.opacity(0.25)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            LinearGradient(colors: [.black.opacity(0.4), .clear], startPoint: .leading, endPoint: .center)
        }
    }
}

#Preview(as: .systemSmall) { TopTaskWidget() } timeline: { Provider.sample }
