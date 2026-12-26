import Foundation
import CoreFoundation

typealias Object = [String:Any]

struct PlannerTool {
    let name: String
    let scope: Int
    let summary: String
    let required: [String]
    let optional: [String]
    init(_ name:String, _ scope:Int, _ summary:String, _ required:[String], _ optional:[String] = []) {
        self.name = name
        self.scope = scope
        self.summary = summary
        self.required = required
        self.optional = optional
    }
    static let fields: [String:Object] = [
        "id":["type":"integer","minimum":1],
        "version":["type":"integer","minimum":1],
        "title":["type":"string","maxLength":150],
        "date":["type":"string","description":"Mac 本地日期 yyyy-MM-dd"],
        "time":["type":"string","description":"HH:mm 或空字符串表示不定时"],
        "category":["type":"integer","enum":[0,1,2,3],"description":"工作0 学习1 生活2 运动3"],
        "status":["type":"integer","enum":[0,1,2],"description":"待办0 进行中1 已完成2"],
        "confirm":["type":"boolean","description":"仅在用户明确同意永久删除后传 true"],
        "minutes":["type":"integer","minimum":1,"maximum":1440,"description":"假设每个定时任务持续的分钟数"]
    ]
    static let all = [
        PlannerTool("list_tasks",1,"按日期或状态筛选任务，省略筛选条件返回全部。",[],["date","status"]),
        PlannerTool("get_schedule",1,"查看指定日期的日程和待办。",["date"]),
        PlannerTool("get_free_time",1,"估算当天空闲时段。忽略不定时任务，包含前一天跨午夜的占用。",["date","minutes"]),
        PlannerTool("create_task",2,"创建一条新任务。重复提交会重复创建。",["title","date"],["time","category","status"]),
        PlannerTool("update_task",2,"只更新指定字段，使用最近查询到的版本。",["id","version"],["title","date","time","category","status"]),
        PlannerTool("complete_task",2,"标记任务为已完成。",["id","version"]),
        PlannerTool("delete_task",3,"永久删除一条任务，先取得用户确认。",["id","version","confirm"])
    ]
    var schema: Object {
        let props = Self.fields.filter { (required + optional).contains($0.key) }
        let spec: Object = ["type":"object","properties":props,"required":required,"additionalProperties":false]
        return ["name":name,"description":summary,"inputSchema":spec,
                "annotations":["readOnlyHint":scope == 1,"destructiveHint":scope > 1 && name != "create_task","openWorldHint":false]]
    }

    func run(_ a:Object, in db: isolated LocalStore) throws -> Object {
        let bad = Failure(message:"参数无效，请检查字段、日期、版本和确认状态。")
        guard required.allSatisfy({ a[$0] != nil }) else { throw bad }
        for (key,value) in a {
            guard (required + optional).contains(key) else { throw bad }
            switch Self.fields[key]?["type"] as? String {
            case "string": guard value is String else { throw bad }
            case "integer":
                guard let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(), value is Int else { throw bad }
            case "boolean":
                guard let n = value as? NSNumber, CFGetTypeID(n) == CFBooleanGetTypeID(), n.boolValue else { throw bad }
            default: throw bad
            }
        }
        let date = a["date"] as? String
        if let day = date { try LocalStore.validate(Item(Title:"Date",Date:day)) }
        let status = a["status"] as? Int
        if let status, !(0...2).contains(status) { throw bad }
        let items = try db.list()
        func record(_ i:Item) -> Object {
            ["id":i.ID,"version":i.Version,"title":i.Title,"date":i.Date,"time":i.Time,"category":i.Category,"status":i.Status]
        }
        if name == "get_free_time" {
            guard let date, let day = Dates.day.date(from:date), let minutes = a["minutes"] as? Int,
                  (1...1440).contains(minutes) else { throw bad }
            let yesterday = Dates.day.string(from:Dates.shift(day,-1))
            var free = [[String:String]]()
            func clock(_ m:Int) -> String { String(format:"%02d:%02d",m/60,m%60) }
            var cursor = 0
            for i in items where (i.Date == date || i.Date == yesterday) && !i.Time.isEmpty {
                guard let h = Int(i.Time.prefix(2)), let m = Int(i.Time.suffix(2)) else { continue }
                let start = h * 60 + m - (i.Date == date ? 0 : 1440)
                if start > cursor { free.append(["start":clock(cursor),"end":clock(start)]) }
                cursor = max(cursor,start + minutes)
            }
            if cursor < 1440 { free.append(["start":clock(cursor),"end":"24:00"]) }
            return ["date":date,"estimated":true,"assumedMinutes":minutes,"ignoresUntimed":true,"free":free]
        }
        if scope == 1 {
            return ["tasks":items.filter { (date == nil || $0.Date == date) && (status == nil || $0.Status == status) }.map(record)]
        }
        var item = Item()
        if name != "create_task" {
            guard let id = a["id"] as? Int, let version = a["version"] as? Int,
                  let old = items.first(where:{ $0.ID == Int64(id) && $0.Version == Int64(version) })
            else { throw Failure(message:"任务不存在或版本已过期，请重新查询。") }
            item = old
        }
        if name == "delete_task" {
            try db.save(item,delete:true)
            return ["deleted":item.ID]
        }
        if name == "update_task" && a.count == 2 { throw bad }
        item.Title = a["title"] as? String ?? item.Title
        item.Date = date ?? item.Date
        item.Time = a["time"] as? String ?? item.Time
        item.Category = a["category"] as? Int ?? item.Category
        item.Status = name == "complete_task" ? 2 : (status ?? item.Status)
        try db.save(item)
        let id = item.ID == 0 ? db.insertedID() : item.ID
        guard let stored = try db.list().first(where:{ $0.ID == id }) else { throw bad }
        return record(stored)
    }
}

struct MCP {
    let db: LocalStore
    let token: String
    private var initialized = false
    init(db:LocalStore, token:String) { self.db = db; self.token = token }

    mutating func reply(_ line:String) async -> Object? {
        var id: Any = NSNull()
        func failure(_ code:Int, _ message:String) -> Object {
            let error: Object = ["code":code,"message":message]
            return ["jsonrpc":"2.0","id":id,"error":error]
        }
        func ok(_ result:Object) -> Object { ["jsonrpc":"2.0","id":id,"result":result] }
        func content(_ text:String, error:Bool = false) -> Object {
            ok(["content":[["type":"text","text":text]],"isError":error])
        }
        guard let raw = try? JSONSerialization.jsonObject(with:Data(line.utf8),options:.fragmentsAllowed)
        else { return failure(-32700,"Parse error") }
        guard let request = raw as? Object, request["jsonrpc"] as? String == "2.0",
              let method = request["method"] as? String else { return failure(-32600,"Invalid request") }
        guard let requestID = request["id"] else { return nil }
        guard requestID is String || requestID is Int else { return failure(-32600,"Invalid id") }
        id = requestID
        let params = request["params"] as? Object ?? [:]
        if method == "ping" { return ok([:]) }
        if method == "initialize" {
            let versions = ["2025-11-25","2025-06-18","2025-03-26","2024-11-05"]
            let v = params["protocolVersion"] as? String ?? ""
            initialized = true
            return ok(["protocolVersion":versions.contains(v) ? v : versions[0],
                       "serverInfo":["name":"dayleaf","version":"2.3.0"],
                       "capabilities":["tools":["listChanged":false]]])
        }
        guard initialized else { return failure(-32002,"Initialize first") }
        let store = db, key = token
        do {
            if method == "tools/list" {
                let level = try await store.withGrant(key,minimum:1) { _, scope in scope }
                return ok(["tools":PlannerTool.all.filter { $0.scope <= level }.map(\.schema)])
            }
            guard method == "tools/call" else { return failure(-32601,"Method not found") }
            guard let tool = PlannerTool.all.first(where:{ $0.name == params["name"] as? String }),
                  let args = (params["arguments"] ?? Object()) as? Object else { return failure(-32602,"Invalid tool or arguments") }
            let result = try await store.withGrant(key,minimum:tool.scope) { connection, _ in
                try tool.run(args,in:connection)
            }
            return content(String(decoding:try JSONSerialization.data(withJSONObject:result),as:UTF8.self))
        } catch {
            return method == "tools/list" ? failure(-32001,error.localizedDescription) : content(error.localizedDescription,error:true)
        }
    }
}

#if MCP_SERVER
@main enum DayleafMCP {
    static func main() async throws {
        var server = MCP(db:LocalStore(),token:ProcessInfo.processInfo.environment["DAYLEAF_MCP_TOKEN"] ?? "")
        while let line = readLine() {
            guard let response = await server.reply(line) else { continue }
            var data = try JSONSerialization.data(withJSONObject:response)
            data.append(10)
            FileHandle.standardOutput.write(data)
        }
    }
}
#endif

#if MCP_CHECK
@main enum CheckMCP {
    static func main() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:dir) }
        let app = LocalStore(directory:dir), client = LocalStore(directory:dir)
        let password = UUID().uuidString
        _ = try await app.login("mcp_test",password:password,register:true)
        let read = try await app.grantMCP(scope:1)
        var server = MCP(db:client,token:read)
        func request(_ method:String, _ params:Object = [:]) async throws -> Object {
            let input:Object = ["jsonrpc":"2.0","id":1,"method":method,"params":params]
            let line = String(decoding:try JSONSerialization.data(withJSONObject:input),as:UTF8.self)
            let reply = await server.reply(line)
            return reply?["result"] as? Object ?? [:]
        }
        @discardableResult func call(_ name:String, _ args:Object, fail:Bool = false) async throws -> Object {
            let r = try await request("tools/call",["name":name,"arguments":args])
            precondition(r["isError"] as? Bool == fail,name)
            if fail { return [:] }
            let text = (r["content"] as! [[String:String]])[0]["text"]!
            return try JSONSerialization.jsonObject(with:Data(text.utf8)) as! Object
        }
        _ = try await request("initialize")
        let tools = try await request("tools/list")
        precondition((tools["tools"] as? [Object])?.count == 3)
        let draft:Object = ["title":"测试","date":"2026-12-26","time":"23:40"]
        try await call("create_task",draft,fail:true)
        let key = try await app.grantMCP(scope:3)
        try await call("list_tasks",[:],fail:true)
        server = MCP(db:client,token:key)
        _ = try await request("initialize")
        let task = try await call("create_task",draft)
        let id = task["id"] as! Int
        let seen = try await app.list()
        precondition(seen.count == 1 && seen[0].ID == Int64(id))
        let schedule = try await call("get_schedule",["date":"2026-12-26"])
        precondition((schedule["tasks"] as? [Object])?.count == 1)
        let free = try await call("get_free_time",["date":"2026-12-27","minutes":60])
        precondition((free["free"] as? [[String:String]])?.first?["start"] == "00:40")
        try await call("update_task",["id":id,"version":1,"title":"改名"])
        try await call("complete_task",["id":id,"version":1],fail:true)
        try await call("complete_task",["id":id,"version":2])
        try await call("delete_task",["id":id,"version":3,"confirm":1],fail:true)
        try await call("delete_task",["id":id,"version":3,"confirm":true])
        let empty = try await app.list()
        precondition(empty.isEmpty)
        _ = try await app.grantMCP(scope:0)
        try await call("list_tasks",[:],fail:true)
        print("MCP permissions, rotation, scheduling, mutation, conflict and revocation passed")
    }
}
#endif
