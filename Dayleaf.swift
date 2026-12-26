import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct Account: Decodable {
    let ID: Int64
    let Name: String
}
struct Item: Codable, Identifiable {
    var ID: Int64 = 0
    var Version: Int64 = 0
    var Title = ""
    var Date = ""
    var Time = ""
    var Category = 0
    var Status = 0
    var id: Int64 { self.ID }
}
struct Snapshot: Decodable {
    let tasks: [Item]
    let ai: Bool
}
enum Dates {
    static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.firstWeekday = 2
        c.timeZone = .current
        return c
    }
    static func formatter(_ pattern: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.calendar = calendar
        f.timeZone = .current
        f.dateFormat = pattern
        return f
    }
    static let day = formatter("yyyy-MM-dd")
    static let clock = formatter("HH:mm")
    static let month = formatter("yyyy年 M月")
    static let label = formatter("M月d日 EEEE")
    static func shift(_ date: Date, _ n: Int, _ unit: Calendar.Component = .day) -> Date {
        calendar.date(byAdding: unit, value: n, to: date) ?? date
    }
    static func grid(_ date: Date, week: Bool) -> [Date] {
        let first = week ? date : calendar.dateInterval(of: .month, for: date)!.start
        let offset = (calendar.component(.weekday, from: first) + 5) % 7
        let count = calendar.range(of: .day, in: .month, for: date)!.count
        let cells = week ? 7 : ((offset + count + 6) / 7) * 7
        return (0..<cells).map { shift(first, $0 - offset) }
    }
}
enum Mode: String, CaseIterable {
    case month = "月", week = "周", day = "日", board = "看板"
}
struct Failure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}
final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

@MainActor final class Planner: ObservableObject {
    private let store = LocalStore()
    @Published var onDevice = UserDefaults.standard.object(forKey:"onDevice") as? Bool ?? true
    static let local = "http://127.0.0.1:17363"
    @Published var endpoint = UserDefaults.standard.string(forKey: "endpoint") ?? Planner.local
    @Published var account: Account?
    @Published var items: [Item] = []
    @Published var hasAI = false
    @Published var date = Date()
    @Published var mode = Mode.month
    @Published var category = -1
    @Published var draft: Item?
    @Published var prompting = false
    @Published var busy = false
    @Published var message = ""
    @Published var offline = false
    private var session = Planner.makeSession()
    private var generation = 0
    private var latest = 0
    private static func makeSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.timeoutIntervalForRequest = 45
        return URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
    }
    var visible: [Item] { items.filter { category == -1 || $0.Category == category } }
    func entries(_ d: Date) -> [Item] {
        let key = Dates.day.string(from: d)
        return visible.filter { $0.Date == key }
    }
    func select(_ d: Date) { date = d }
    func create(_ d: Date, hour: Int? = nil, status: Int = 0) {
        draft = Item(Date: Dates.day.string(from: d),
                     Time: hour.map { String(format: "%02d:00", $0) } ?? "",
                     Category: max(category, 0), Status: status)
    }
    private func reset() {
        generation += 1
        session.invalidateAndCancel()
        session = Self.makeSession()
        items = []; account = nil; category = -1; hasAI = false
        draft = nil; prompting = false; offline = false; message = ""
        date = Date(); mode = .month
    }
    private func request(_ path: String, _ method: String = "GET", _ data: Data? = nil) async throws -> Data {
        let stamp = generation
        guard let url = URL(string: endpoint + "/api/" + path) else { throw Failure(message: "服务地址无效") }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.httpBody = data
        req.setValue(endpoint, forHTTPHeaderField: "Origin")
        req.setValue("1", forHTTPHeaderField: "X-Dayleaf")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let user = account { req.setValue(String(user.ID), forHTTPHeaderField: "X-Account") }
        let (body, response) = try await session.data(for: req)
        guard generation == stamp else { throw CancellationError() }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        switch status {
        case 200,204: return body
        case 400: throw Failure(message: "请检查任务内容或账号格式。")
        case 401:
            if account != nil { reset(); throw Failure(message: "登录已过期，请重新登录。") }
            throw Failure(message: "用户名或密码错误。")
        case 403: throw Failure(message: "请检查邀请码和服务器地址。")
        case 409:
            if path == "register" { throw Failure(message: "用户名已被使用。") }
            if path == "import" { throw Failure(message: "这个账号已经导入过旧日程。") }
            throw Failure(message: "其他设备已修改此任务。请保留你的修改，关闭编辑框并刷新。")
        case 429: throw Failure(message: "请求过于频繁，请稍后再试。")
        case 502,503: throw Failure(message: "请检查服务器和 DeepSeek 配置。")
        default: throw Failure(message: "服务返回错误 \(status)。")
        }
    }
    private func perform(_ operation: () async throws -> Void) async {
        guard !busy else { return }
        busy = true; message = ""
        defer { busy = false }
        do { try await operation() }
        catch is CancellationError {}
        catch let e as URLError { message = "网络请求失败，请检查服务地址和网络。\(e.localizedDescription)" }
        catch { message = error.localizedDescription }
    }
    func login(_ name: String, password: String, invite: String, register: Bool) async {
        await perform {
            if onDevice {
                reset()
                account = try await store.login(name, password:password, register:register)
                UserDefaults.standard.set(true, forKey:"onDevice")
                await refresh()
                return
            }
            let site = endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            guard let u = URLComponents(string: site), u.host?.isEmpty == false,
                  u.user == nil, u.password == nil, u.query == nil, u.fragment == nil,
                  u.path.isEmpty, site == Self.local || u.scheme == "https" else {
                throw Failure(message: "使用默认本机地址或受信任的 HTTPS 根地址。")
            }
            endpoint = site
            reset()
            let payload = try JSONEncoder().encode(["Username": name, "Password": password, "Invite": invite])
            let result = try await request(register ? "register" : "login", "POST", payload)
            account = try JSONDecoder().decode(Account.self, from: result)
            UserDefaults.standard.set(site, forKey: "endpoint")
            UserDefaults.standard.set(false, forKey:"onDevice")
            await refresh()
        }
    }
    func refresh() async {
        guard account != nil else { return }
        latest += 1
        let index = latest, stamp = generation
        do {
            if onDevice {
                let rows = try await store.list()
                guard index == latest, generation == stamp else { return }
                items = rows; hasAI = !LocalAI.key.isEmpty; offline = false
                return
            }
            let result = try await request("tasks")
            let data = try JSONDecoder().decode(Snapshot.self, from: result)
            guard index == latest, generation == stamp else { return }
            items = data.tasks; hasAI = data.ai; offline = false
        } catch {
            if account == nil { message = "请重新登录。" }
            else if stamp == generation && index == latest {
                if onDevice { message = error.localizedDescription } else { offline = true }
            }
        }
    }
    func logout() async {
        guard !busy else { return }
        busy = true
        if onDevice {
            await store.logout()
            reset()
            busy = false
            return
        }
        do { _ = try await request("logout", "POST", Data("{}".utf8)); reset() }
        catch { reset(); message = "已清除本机登录。服务器未确认撤销会话。" }
        busy = false
    }
    func save(_ item: Item, delete: Bool = false) async {
        await perform {
            if onDevice {
                try await store.save(item,delete:delete)
            } else if delete {
                _ = try await request("tasks/\(item.ID)?version=\(item.Version)", "DELETE")
            } else {
                _ = try await request("tasks", "POST", JSONEncoder().encode(item))
            }
            if !delete {
                if let d = Dates.day.date(from: item.Date) { date = d }
                if category != item.Category { category = -1 }
            }
            draft = nil
            await refresh()
        }
    }
    func change(_ id: String, date: Date? = nil, hour: Int? = nil, status: Int? = nil) -> Bool {
        guard let item = items.first(where: { String($0.ID) == id }) else { return false }
        var proposed = item
        if let d = date { proposed.Date = Dates.day.string(from: d) }
        if let h = hour { proposed.Time = String(format: "%02d:00", h) }
        if let s = status { proposed.Status = s }
        let changed = proposed
        Task { await save(changed) }
        return true
    }
    func parse(_ prompt: String) async {
        await perform {
            if onDevice {
                let proposal = try await LocalAI.parse(prompt)
                prompting = false
                draft = proposal
                return
            }
            let data = try await request("parse", "POST", JSONEncoder().encode(prompt))
            let proposal = try JSONDecoder().decode(Item.self, from: data)
            guard proposal.ID == 0, (0...3).contains(proposal.Category), (0...2).contains(proposal.Status) else {
                throw Failure(message: "草稿格式无效")
            }
            prompting = false
            draft = proposal
        }
    }
    func manageMCP() async {
        guard onDevice, let current = account else { return }
        let prompt = NSAlert()
        prompt.messageText = "MCP 授权 · " + current.Name
        prompt.informativeText = "选择本机客户端权限。生成配置会替换之前的授权，退出账号后仍有效。配置文件含密钥，请勿分享。"
        let access = NSPopUpButton(frame: NSRect(x:0, y:0, width:260, height:28))
        access.addItems(withTitles:["仅查询","查询、新增和修改","读写并允许永久删除"])
        prompt.accessoryView = access
        for title in ["生成配置","取消","撤销授权"] { prompt.addButton(withTitle:title) }
        let choice = prompt.runModal()
        guard choice == .alertFirstButtonReturn || choice == .alertThirdButtonReturn else { return }
        let level = choice == .alertThirdButtonReturn ? 0 : access.indexOfSelectedItem + 1
        await perform {
            let token = try await store.grantMCP(scope:level)
            if level == 0 {
                let notice = NSAlert()
                notice.messageText = "已撤销该账号的 MCP 授权"
                notice.runModal()
                return
            }
            let path = Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/dayleaf-mcp").path
            let entry: [String:Any] = ["command":path, "env":["DAYLEAF_MCP_TOKEN":token]]
            let data = try JSONSerialization.data(withJSONObject:["mcpServers":["dayleaf":entry]], options:[.prettyPrinted,.withoutEscapingSlashes])
            let fm = FileManager.default
            let folder = fm.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("Dayleaf/Local")
            let file = folder.appendingPathComponent("dayleaf-mcp-\(current.ID).json")
            try data.write(to:file,options:.atomic)
            try fm.setAttributes([.posixPermissions:0o600],ofItemAtPath:file.path)
            NSWorkspace.shared.activateFileViewerSelecting([file])
        }
    }

    func importFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let file = panel.url else { return }
        do {
            let data = try Data(contentsOf: file)
            guard data.count <= 8*1024*1024, let rows = try JSONSerialization.jsonObject(with: data) as? [[String:Any]],
                  (1...10000).contains(rows.count) else { throw Failure(message: "需要 1–10000 条、最大 8 MB 的 JSON 文件。") }
            let alert = NSAlert()
            alert.messageText = "向 \(account?.Name ?? "") 追加 \(rows.count) 条日程？"
            alert.informativeText = "每个账号只能导入一次。"
            alert.addButton(withTitle: "导入"); alert.addButton(withTitle: "取消")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            Task {
                await perform {
                    if onDevice { try await store.importData(data) }
                    else { _ = try await request("import", "POST", data) }
                    await refresh()
                }
            }
        } catch { message = error.localizedDescription }
    }
}

#if !STORE_TEST && !MCP_SERVER && !MCP_CHECK
@main struct DayleafApp: App {
    @StateObject private var planner = Planner()
    @AppStorage("appearance") private var appearance = 0
    var body: some Scene {
        Window("Dayleaf · 日序", id: "planner") {
            RootView().environmentObject(planner)
                .preferredColorScheme(appearance == 0 ? nil : appearance == 1 ? .light : .dark)
                .frame(minWidth: 1030, minHeight: 660)
                .onAppear {
                    NSApp.setActivationPolicy(.regular)
                    NSApp.activate(ignoringOtherApps: true)
                }
        }
        .defaultSize(width: 1290, height: 800)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("新建任务") { planner.create(planner.date) }
                    .keyboardShortcut("n").disabled(planner.account == nil || planner.draft != nil || planner.prompting)
                Button("MCP 授权…") { Task { await planner.manageMCP() } }
                    .disabled(!planner.onDevice || planner.account == nil || planner.busy)
                Button("刷新日程") { Task { await planner.refresh() } }
                    .keyboardShortcut("r").disabled(planner.account == nil)
            }
        }
        MenuBarExtra("Dayleaf", systemImage: "calendar") {
            QuickMenu().environmentObject(planner)
        }
    }
}
#endif
struct QuickMenu: View {
    @EnvironmentObject var planner: Planner
    @Environment(\.openWindow) var openWindow
    var body: some View {
        Button("打开日序") {
            openWindow(id: "planner")
            NSApp.activate(ignoringOtherApps: true)
        }
        if planner.account != nil {
            Divider()
            ForEach(planner.items.filter { $0.Date == Dates.day.string(from: Date()) && $0.Status != 2 }.prefix(8)) { item in
                Button(item.Time + " " + item.Title) {
                    openWindow(id: "planner")
                    NSApp.activate(ignoringOtherApps: true)
                    planner.draft = item
                }
            }
        }
        Divider()
        Button("退出 Dayleaf") { NSApp.terminate(nil) }
    }
}
