import SwiftUI
import AppKit

private let categories = ["工作","学习","生活","运动"]
private let colors: [Color] = [.blue,.purple,.orange,.green]
private let stages = ["待开始","进行中","已完成"]
private let columns = Array(repeating: GridItem(.flexible(minimum: 44), spacing: 1), count: 7)

struct RootView: View {
    @EnvironmentObject var p: Planner
    var body: some View {
        Group {
            if p.account == nil {
                LoginView()
            } else {
                HStack(spacing: 0) {
                    Sidebar().frame(width: 205)
                    Divider()
                    VStack(spacing: 12) {
                        CalendarHeader()
                        if p.offline {
                            Label("同步中断，正在显示上次读取的数据", systemImage: "wifi.exclamationmark")
                                .foregroundStyle(.orange)
                        }
                        if !p.message.isEmpty && p.draft == nil && !p.prompting {
                            ErrorStrip()
                        }
                        switch p.mode {
                        case .month, .week: CalendarGrid()
                        case .day: Timeline()
                        case .board: Board()
                        }
                    }
                    .padding(16).frame(maxWidth: .infinity, maxHeight: .infinity)
                    Divider()
                    Agenda().frame(width: 248)
                }
                .sheet(item: $p.draft) { item in Editor(item: item) }
                .sheet(isPresented: $p.prompting) { PromptView() }
                .task {
                    guard !p.onDevice else { return }
                    while !Task.isCancelled {
                        do { try await Task.sleep(for: .seconds(15)) } catch { break }
                        if !p.busy { await p.refresh() }
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                    if !p.busy { Task { await p.refresh() } }
                }
            }
        }
        .tint(.primary)
    }
}
private struct ErrorStrip: View {
    @EnvironmentObject var p: Planner
    var body: some View {
        HStack {
            Text(p.message).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button { p.message = "" } label: { Image(systemName: "xmark") }.buttonStyle(.plain)
        }.padding(8).background(Color.red.opacity(0.07), in: RoundedRectangle(cornerRadius: 8))
    }
}
private struct LoginView: View {
    @EnvironmentObject var p: Planner
    @State private var name = ""
    @State private var password = ""
    @State private var invitation = ""
    @State private var register = false
    @State private var configure = false
    var body: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)
            VStack(alignment: .leading, spacing: 18) {
                Label("Dayleaf", systemImage: "calendar").font(.system(size: 28, weight: .bold, design: .serif))
                Text(register ? "创建账号" : "登录日序").font(.title2.bold())
                Picker("存储位置",selection:$p.onDevice) {
                    Text("本机 SQLite").tag(true)
                    Text("服务器").tag(false)
                }.pickerStyle(.segmented).labelsHidden()
                .onChange(of:p.onDevice) { _ in
                    password = ""; invitation = ""; p.message = ""
                }
                Text(p.onDevice ? "数据只保存在这台 Mac，首次使用请创建本机账号。" : "使用服务器账号登录。不会自动合并本机数据。")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                TextField("用户名（3–32 位字母、数字或下划线）", text: $name)
                SecureField("密码（至少 10 个字符）", text: $password)
                if register && !p.onDevice { SecureField("启动时终端显示的邀请码", text: $invitation) }
                if !p.onDevice { DisclosureGroup("服务器地址", isExpanded: $configure) {
                    TextField("HTTPS 服务地址", text: $p.endpoint)
                        .padding(.top, 8)
                }.font(.callout) }
                if !p.message.isEmpty { ErrorStrip() }
                Button {
                    Task { await p.login(name, password: password, invite: invitation, register: register) }
                } label: {
                    Text(p.busy ? "正在连接…" : register ? "注册并登录" : "登录").frame(maxWidth: .infinity)
                }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                    .disabled(name.isEmpty || password.isEmpty || (register && !p.onDevice && invitation.isEmpty))
                Button(register ? "已有账号？登录" : "首次使用？创建账号") {
                    register.toggle(); p.message = ""
                }.buttonStyle(.plain).foregroundStyle(.secondary)
            }
            .controlSize(.large).disabled(p.busy)
            .padding(34).frame(width: 410)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).stroke(.quaternary))
            .shadow(color: .black.opacity(0.06), radius: 28, y: 8)
        }
    }
}
private struct Sidebar: View {
    @EnvironmentObject var p: Planner
    @AppStorage("appearance") var appearance = 0
    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            Label("Dayleaf", systemImage: "calendar").font(.system(size: 22, weight: .bold, design: .serif))
            Text((p.account?.Name ?? "") + (p.onDevice ? " · 本机" : " · 服务器")).foregroundStyle(.secondary)
            Divider()
            Button { p.mode = .month } label: { Label("日历", systemImage: "calendar") }
            Button { p.date = Date(); p.mode = .day } label: { Label("今天", systemImage: "sun.max") }
            Button { p.mode = .board } label: { Label("任务看板", systemImage: "rectangle.split.3x1") }
            Divider()
            Text("我的分类").font(.caption).foregroundStyle(.secondary)
            ForEach(-1..<4, id: \.self) { i in
                Button {
                    p.category = i
                } label: {
                    HStack {
                        Circle().fill(i < 0 ? Color.primary : colors[i]).frame(width: 9, height: 9)
                        Text(i < 0 ? "全部" : categories[i])
                        Spacer()
                        if p.category == i { Image(systemName: "checkmark").font(.caption.bold()) }
                    }.contentShape(Rectangle())
                }
            }
            Spacer()
            Button { p.message = ""; p.prompting = true } label: { Label("DeepSeek 录入", systemImage: "sparkles") }
            Button { p.importFile() } label: { Label("导入旧版日程", systemImage: "square.and.arrow.down") }
                .disabled(p.busy)
            Picker("外观", selection: $appearance) {
                Text("系统").tag(0); Text("浅色").tag(1); Text("深色").tag(2)
            }.labelsHidden().pickerStyle(.segmented)
            Divider()
            Button { Task { await p.logout() } } label: { Label("退出登录", systemImage: "rectangle.portrait.and.arrow.right") }
                .foregroundStyle(.secondary).disabled(p.busy)
        }
        .padding(20).buttonStyle(.plain).frame(maxHeight: .infinity).background(.bar)
    }
}
private struct CalendarHeader: View {
    @EnvironmentObject var p: Planner
    func move(_ n: Int) {
        p.date = Dates.shift(p.date, p.mode == .week ? n * 7 : n, p.mode == .month ? .month : .day)
    }
    var body: some View {
        HStack {
            Text(p.mode == .board ? "任务看板" : Dates.month.string(from: p.date))
                .font(.title2.bold()).lineLimit(1)
            if p.mode != .board {
                Button { move(-1) } label: { Image(systemName: "chevron.left") }
                Button { move(1) } label: { Image(systemName: "chevron.right") }
                Button("今天") { p.date = Date() }
            }
            Spacer()
            Picker("视图", selection: $p.mode) {
                ForEach(Mode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.labelsHidden().pickerStyle(.segmented).frame(width: 170)
            Button { p.create(p.date) } label: { Image(systemName: "plus") }
                .buttonStyle(.borderedProminent).help("新建任务 ⌘N")
        }
    }
}
private struct CalendarGrid: View {
    @EnvironmentObject var p: Planner
    var body: some View {
        GeometryReader { proxy in
            let week = p.mode == .week
            let dates = Dates.grid(p.date, week: week)
            let rows = dates.count / 7
            let height = max(86, (proxy.size.height - 34) / CGFloat(rows) - 1)
            VStack(spacing: 1) {
                LazyVGrid(columns: columns, spacing: 1) {
                    ForEach(["一","二","三","四","五","六","日"], id: \.self) { d in
                        Text("周" + d).foregroundStyle(.secondary).frame(height: 30)
                    }
                }
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 1) {
                        ForEach(dates, id: \.self) { date in
                            DayCell(day: date, height: height, week: week)
                        }
                    }.background(Color(nsColor: .separatorColor))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 11))
            .overlay(RoundedRectangle(cornerRadius: 11).stroke(.quaternary))
        }
    }
}
private struct DayCell: View {
    @EnvironmentObject var p: Planner
    let day: Date
    let height: CGFloat
    let week: Bool
    var body: some View {
        let cal = Dates.calendar
        let selected = cal.isDate(day, inSameDayAs: p.date)
        let today = cal.isDateInToday(day)
        let entries = p.entries(day)
        let count = max(1, Int((height - 54) / 24))
        VStack(spacing: 3) {
            Text(String(cal.component(.day, from: day)))
                .font(.body.weight(.medium))
                .foregroundStyle(today ? Color(nsColor: .windowBackgroundColor) : Color.primary)
                .frame(width: 24, height: 24)
                .background(Circle().fill(today ? Color.primary : Color.clear))
                .opacity(week || cal.isDate(day, equalTo: p.date, toGranularity: .month) ? 1 : 0.4)
            ForEach(entries.prefix(count)) { item in
                Button { p.draft = item } label: {
                    Text((week && !item.Time.isEmpty ? item.Time + " " : "") + item.Title)
                        .strikethrough(item.Status == 2).lineLimit(1).font(.caption)
                        .padding(.horizontal,4).frame(maxWidth: .infinity, minHeight: 20, alignment: .leading)
                        .background(colors[item.Category].opacity(0.18), in: RoundedRectangle(cornerRadius: 4))
                }.buttonStyle(.plain).draggable(String(item.ID)).help(item.Title)
            }
            if entries.count > count { Text("+\(entries.count-count)").font(.caption2) }
            Spacer(minLength: 0)
        }
        .padding(4).frame(maxWidth: .infinity).frame(height: height).clipped()
        .background(Color(nsColor: .controlBackgroundColor))
        .overlay { if selected { Rectangle().strokeBorder(Color.primary, lineWidth: 1.5).allowsHitTesting(false) } }
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { p.date = day; p.create(day) }
        .onTapGesture { p.date = day }
        .dropDestination(for: String.self) { values, _ in p.change(values.first ?? "", date: day) }
    }
}
private struct TaskRow: View {
    @EnvironmentObject var p: Planner
    let item: Item
    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Button {
                var copy = item
                copy.Status = item.Status == 2 ? 0 : 2
                let changed = copy
                Task { await p.save(changed) }
            } label: {
                Image(systemName: item.Status == 2 ? "checkmark.circle.fill" : "circle").font(.title3)
            }.disabled(p.busy)
            Button { p.message = ""; p.draft = item } label: {
                VStack(alignment: .leading, spacing: 6) {
                    Text(item.Title).lineLimit(3).strikethrough(item.Status == 2)
                    HStack(spacing: 5) {
                        Circle().fill(colors[item.Category]).frame(width: 7, height: 7)
                        Text(categories[item.Category])
                        if p.mode == .board { Text(String(item.Date.suffix(5))) }
                        Text(item.Time)
                    }.font(.caption).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }
        }.buttonStyle(.plain).padding(.vertical, 7).draggable(String(item.ID))
    }
}
private struct Agenda: View {
    @EnvironmentObject var p: Planner
    var body: some View {
        let list = p.entries(p.date)
        let done = list.filter { $0.Status == 2 }
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(Dates.calendar.isDateInToday(p.date) ? "今日待办" : "当日待办").font(.title2.bold())
                Spacer()
                Button { p.create(p.date) } label: { Image(systemName: "plus") }.buttonStyle(.plain)
            }
            Text(Dates.label.string(from:p.date)).foregroundStyle(.secondary)
            HStack { Text("完成进度"); Spacer(); Text("\(done.count) / \(list.count)") }.font(.callout)
            ProgressView(value: Double(done.count), total: Double(max(1,list.count)))
            ScrollView {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(list.filter { $0.Status != 2 }) { item in TaskRow(item: item); Divider() }
                    Button { p.create(p.date) } label: { Label("添加待办", systemImage: "plus") }
                        .buttonStyle(.plain).foregroundStyle(.secondary).padding(.vertical,10)
                    if !done.isEmpty {
                        Divider()
                        Text("已完成").font(.headline).padding(.top, 8)
                        ForEach(done) { item in TaskRow(item: item).opacity(0.65) }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }.padding(18).background(Color(nsColor: .controlBackgroundColor))
    }
}
private struct Timeline: View {
    @EnvironmentObject var p: Planner
    var body: some View {
        let list = p.entries(p.date)
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(-1..<24, id: \.self) { hour in
                        HStack(alignment: .top) {
                            Text(hour < 0 ? "全天" : String(format:"%02d:00",hour))
                                .font(.caption.monospacedDigit()).foregroundStyle(.secondary).frame(width: 48)
                            VStack {
                                ForEach(list.filter { (Int($0.Time.prefix(2)) ?? -1) == hour }) { item in TaskRow(item:item) }
                            }.frame(maxWidth:.infinity)
                            Button { p.create(p.date, hour: hour < 0 ? nil : hour) } label: { Image(systemName:"plus") }
                                .buttonStyle(.plain)
                        }
                        .padding(8).frame(minHeight: 48).contentShape(Rectangle()).id(hour)
                        .dropDestination(for: String.self) { values, _ in
                            guard hour >= 0 else { return false }
                            return p.change(values.first ?? "", date: p.date, hour: hour)
                        }
                        Divider()
                    }
                }
            }.onAppear { proxy.scrollTo(list.contains(where: { $0.Time.isEmpty }) ? -1 : 8, anchor: .top) }
        }
    }
}
private struct Board: View {
    @EnvironmentObject var p: Planner
    var body: some View {
        HStack(alignment:.top, spacing:10) {
            ForEach(0..<3, id:\.self) { index in
                let items = p.visible.filter { $0.Status == index }
                VStack {
                    HStack {
                        Text(stages[index]).font(.headline)
                        Text(String(items.count)).foregroundStyle(.secondary)
                        Spacer()
                        Button { p.create(p.date,status:index) } label: { Image(systemName:"plus") }.buttonStyle(.plain)
                    }
                    ScrollView {
                        VStack {
                            ForEach(items) { item in
                                TaskRow(item:item).padding(8)
                                    .background(Color(nsColor:.controlBackgroundColor),in: RoundedRectangle(cornerRadius:9))
                            }
                        }.frame(maxWidth:.infinity)
                    }
                }.padding(10).frame(maxWidth:.infinity,maxHeight:.infinity)
                .background(Color.secondary.opacity(0.07),in:RoundedRectangle(cornerRadius:12))
                .dropDestination(for:String.self) { values,_ in p.change(values.first ?? "",status:index) }
            }
        }
    }
}
private struct Editor: View {
    @EnvironmentObject var p: Planner
    @State private var item: Item
    @State private var day: Date
    @State private var time: Date
    @State private var timed: Bool
    @State private var deleting = false
    init(item: Item) {
        _item = State(initialValue:item)
        _day = State(initialValue:Dates.day.date(from:item.Date) ?? Date())
        _time = State(initialValue:Dates.clock.date(from:item.Time) ?? Date())
        _timed = State(initialValue:!item.Time.isEmpty)
    }
    var body: some View {
        VStack(alignment:.leading, spacing:18) {
            Text(item.ID == 0 ? "新建任务" : "编辑任务").font(.title2.bold())
            TextField("准备做什么？",text:$item.Title).controlSize(.large)
            DatePicker("日期",selection:$day,displayedComponents:.date)
            HStack {
                Toggle("指定时间",isOn:$timed)
                Spacer()
                if timed { DatePicker("时间",selection:$time,displayedComponents:.hourAndMinute).labelsHidden() }
            }
            Picker("分类",selection:$item.Category) {
                ForEach(0..<4,id:\.self) { i in Text(categories[i]).tag(i) }
            }.pickerStyle(.segmented)
            Picker("状态",selection:$item.Status) {
                ForEach(0..<3,id:\.self) { i in Text(stages[i]).tag(i) }
            }.pickerStyle(.segmented)
            if !p.message.isEmpty { ErrorStrip() }
            HStack {
                if item.ID > 0 {
                    Button("删除",role:.destructive) { deleting = true }
                        .confirmationDialog("删除这条任务？",isPresented:$deleting) {
                            Button("删除",role:.destructive) { Task { await p.save(item,delete:true) } }
                        }
                }
                Spacer()
                Button("取消") { p.message = ""; p.draft = nil }.keyboardShortcut(.cancelAction)
                Button("保存") {
                    item.Date = Dates.day.string(from:day)
                    item.Time = timed ? Dates.clock.string(from:time) : ""
                    Task { await p.save(item) }
                }.keyboardShortcut(.defaultAction)
                    .disabled(item.Title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || item.Title.unicodeScalars.count > 150)
            }
        }.padding(26).frame(width:430).disabled(p.busy).interactiveDismissDisabled(p.busy)
    }
}
private struct PromptView: View {
    @EnvironmentObject var p: Planner
    @State private var text = ""
    var body: some View {
        VStack(alignment:.leading,spacing:16) {
            Text("DeepSeek 录入").font(.title2.bold())
            if p.hasAI {
                Text("只发送输入内容、日期和解析规则。请核对草稿后再保存。").foregroundStyle(.secondary)
                TextField("明天晚上七点读 Go 源码",text:$text,axis:.vertical).lineLimit(3...6)
            } else {
                Text(p.onDevice ? "本机未配置 DEEPSEEK_API_KEY。请按 README 从终端启动应用。" : "服务端尚未配置 DEEPSEEK_API_KEY。请在 .env 中配置并重启服务。")
            }
            if !p.message.isEmpty { ErrorStrip() }
            HStack {
                Spacer()
                Button("取消") { p.prompting = false; p.message = "" }.keyboardShortcut(.cancelAction)
                if p.hasAI {
                    Button(p.busy ? "解析中…" : "生成草稿") { Task { await p.parse(text) } }
                        .keyboardShortcut(.defaultAction).disabled(text.isEmpty || text.count > 500)
                }
            }
        }.padding(24).frame(width:440).disabled(p.busy).interactiveDismissDisabled(p.busy)
    }
}
