import CryptoKit
import Foundation
import SQLite3
import CommonCrypto
import Security

// Only this actor owns the database handle. Each operation uses the authenticated owner.
actor LocalStore {
    private var db: OpaquePointer?
    private var owner: Int64?
    private let folder: URL
    init(directory: URL? = nil) {
        folder = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Dayleaf/Local", isDirectory: true)
    }
    deinit { if let db { sqlite3_close(db) } }
    private let storageError = Failure(message: "本机数据库操作失败。请检查磁盘空间和目录权限。")
    private let conflict = Failure(message: "记录已变更。请刷新后重新编辑。")
    private func open() throws {
        if db != nil { return }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        var handle: OpaquePointer?
        let path = folder.appendingPathComponent("dayleaf.sqlite").path
        guard sqlite3_open_v2(path, &handle, SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK,
              let connection = handle else {
            if let handle { sqlite3_close(handle) }
            throw storageError
        }
        db = connection
        sqlite3_busy_timeout(connection, 4000)
        do {
            try execute("PRAGMA foreign_keys=ON")
            try execute("""
                CREATE TABLE IF NOT EXISTS accounts(
                  id INTEGER PRIMARY KEY, name TEXT UNIQUE NOT NULL,
                  salt TEXT NOT NULL, verifier TEXT NOT NULL, imported INTEGER NOT NULL DEFAULT 0)
                """)
            try execute("""
                CREATE TABLE IF NOT EXISTS tasks(
                  id INTEGER PRIMARY KEY AUTOINCREMENT,
                  owner INTEGER NOT NULL REFERENCES accounts(id),
                  title TEXT NOT NULL, day TEXT NOT NULL, clock TEXT NOT NULL,
                  category INTEGER NOT NULL CHECK(category BETWEEN 0 AND 3),
                  status INTEGER NOT NULL CHECK(status BETWEEN 0 AND 2),
                  version INTEGER NOT NULL DEFAULT 1)
                """)
            try execute("CREATE INDEX IF NOT EXISTS by_day ON tasks(owner,day,clock)")
            try execute("CREATE TABLE IF NOT EXISTS mcp_grants(owner INTEGER PRIMARY KEY REFERENCES accounts(id), digest TEXT UNIQUE NOT NULL, scope INTEGER NOT NULL CHECK(scope BETWEEN 1 AND 3))")
        } catch {
            sqlite3_close(connection); db = nil; throw error
        }
    }
    private func query(_ sql: String, _ values: [String] = []) throws -> [[String]] {
        var stmt: OpaquePointer?
        guard let db, sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { throw storageError }
        defer { sqlite3_finalize(stmt) }
        for (index, value) in values.enumerated() {
            let result = value.withCString {
                sqlite3_bind_text(stmt, Int32(index + 1), $0, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            }
            guard result == SQLITE_OK else { throw storageError }
        }
        var output: [[String]] = []
        while true {
            switch sqlite3_step(stmt) {
            case SQLITE_DONE: return output
            case SQLITE_ROW:
                var row: [String] = []
                for i in 0..<sqlite3_column_count(stmt) {
                    guard let text = sqlite3_column_text(stmt, i) else { throw storageError }
                    row.append(String(cString: text))
                }
                output.append(row)
            default: throw storageError
            }
        }
    }
    private func execute(_ sql: String, _ values: [String] = []) throws {
        _ = try query(sql, values)
    }
    private func verifier(_ password: String, _ salt: [UInt8]) throws -> [UInt8] {
        var key = [UInt8](repeating: 0, count: 32)
        let result = password.withCString { ptr in
            CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), ptr, password.utf8.count,
                salt, salt.count, CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), 600_000, &key, 32)
        }
        guard result == 0 else { throw storageError }
        return key
    }
    func login(_ username: String, password: String, register: Bool) throws -> Account {
        owner = nil
        let name = username.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard name.range(of: "^[a-z0-9_]{3,32}$", options: .regularExpression) != nil,
              password.count >= 10, password.utf8.count <= 72 else {
            throw Failure(message: "用户名限 3–32 位英文字母、数字或下划线。密码至少 10 个字符，最多 72 字节。")
        }
        try open()
        let record = try query("SELECT id,salt,verifier FROM accounts WHERE name=?", [name]).first
        let uid: Int64
        if register {
            guard record == nil else { throw Failure(message: "本机已有这个用户名，请直接登录。") }
            var salt = [UInt8](repeating: 0, count: 16)
            guard SecRandomCopyBytes(kSecRandomDefault, 16, &salt) == errSecSuccess else { throw storageError }
            let key = try verifier(password, salt)
            try execute("INSERT INTO accounts(name,salt,verifier) VALUES(?,?,?)",
                        [name, Data(salt).base64EncodedString(), Data(key).base64EncodedString()])
            uid = sqlite3_last_insert_rowid(db)
        } else {
            guard let row = record, let id = Int64(row[0]), let salt = Data(base64Encoded: row[1]),
                  let hash = Data(base64Encoded: row[2]), hash.count == 32 else {
                throw Failure(message: "本机账号或密码错误。首次使用请先注册。")
            }
            let candidate = try verifier(password, Array(salt))
            var diff: UInt8 = 0
            for (a,b) in zip(candidate,hash) { diff |= a ^ b }
            guard diff == 0 else { throw Failure(message: "本机账号或密码错误。") }
            uid = id
        }
        owner = uid
        return Account(ID: uid, Name: name)
    }
    func logout() { owner = nil }
    private func user() throws -> String {
        guard let owner else { throw Failure(message: "请先登录本机账号。") }
        return String(owner)
    }
    func list() throws -> [Item] {
        let rows = try query("SELECT id,version,title,day,clock,category,status FROM tasks WHERE owner=? ORDER BY day,clock='',clock,id", [user()])
        return try rows.map { row in
            guard let id = Int64(row[0]), let v = Int64(row[1]), let c = Int(row[5]),
                  let s = Int(row[6]), (0...3).contains(c), (0...2).contains(s) else { throw storageError }
            return Item(ID: id,Version: v,Title: row[2],Date: row[3],Time: row[4],Category: c,Status: s)
        }
    }
    static func validate(_ item: Item) throws {
        let title = item.Title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title.unicodeScalars.count <= 150, !title.contains("\0"),
              (0...3).contains(item.Category), (0...2).contains(item.Status),
              let date = Dates.day.date(from: item.Date), Dates.day.string(from: date) == item.Date,
              item.Time.isEmpty || item.Time.range(of: "^([01][0-9]|2[0-3]):[0-5][0-9]$", options: .regularExpression) != nil else {
            throw Failure(message: "请检查标题、日期、时间与分类。")
        }
    }
    func save(_ item: Item, delete: Bool = false) throws {
        let uid = try user()
        let whereKey = [uid, String(item.ID), String(item.Version)]
        if delete {
            try execute("DELETE FROM tasks WHERE owner=? AND id=? AND version=?",whereKey)
        } else {
            try Self.validate(item)
            let values = [item.Title.trimmingCharacters(in:.whitespacesAndNewlines), item.Date, item.Time,
                          String(item.Category), String(item.Status)]
            if item.ID == 0 {
                try execute("INSERT INTO tasks(title,day,clock,category,status,owner) VALUES(?,?,?,?,?,?)",values + [uid])
            } else {
                try execute("UPDATE tasks SET title=?,day=?,clock=?,category=?,status=?,version=version+1 WHERE owner=? AND id=? AND version=?",values + whereKey)
            }
        }
        guard sqlite3_changes(db) == 1 else { throw conflict }
    }
    func importData(_ data: Data) throws {
        struct Legacy: Decodable {
            let Title, Date, Time: String
            let Category, Status: Int
        }
        let uid = try user()
        let rows = try JSONDecoder().decode([Legacy].self, from:data)
        guard (1...10000).contains(rows.count) else { throw storageError }
        try execute("BEGIN IMMEDIATE")
        do {
            try execute("UPDATE accounts SET imported=1 WHERE id=? AND imported=0",[uid])
            guard sqlite3_changes(db) == 1 else { throw Failure(message:"该本机账号已导入过数据。") }
            for row in rows {
                try save(Item(Title:row.Title, Date:row.Date, Time:row.Time, Category:row.Category, Status:row.Status))
            }
            try execute("COMMIT")
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
    }
}

enum LocalAI {
    static var key: String { ProcessInfo.processInfo.environment["DEEPSEEK_API_KEY"] ?? "" }
    static func parse(_ text: String) async throws -> Item {
        guard !key.isEmpty else { throw Failure(message:"请先配置本机 DeepSeek 密钥。") }
        var r = URLRequest(url: URL(string:"https://api.deepseek.com/chat/completions")!)
        r.timeoutInterval = 40
        r.httpMethod = "POST"
        r.setValue("Bearer " + key, forHTTPHeaderField:"Authorization")
        r.setValue("application/json", forHTTPHeaderField:"Content-Type")
        let system = "今天是 \(Dates.day.string(from:Date()))。只提取一条任务并返回 JSON。Title 为标题，Date 为 yyyy-MM-dd，未指定用今天。Time 为 HH:mm，未指定用空字符串。Category 为数字，工作0 学习1 生活2 运动3。"
        let body: [String:Any] = ["model":ProcessInfo.processInfo.environment["DEEPSEEK_MODEL"] ?? "deepseek-v4-flash",
            "thinking":["type":"disabled"], "response_format":["type":"json_object"],
            "messages":[["role":"system","content":system],["role":"user","content":text]]]
        r.httpBody = try JSONSerialization.data(withJSONObject:body)
        let session = URLSession(configuration:.ephemeral,delegate:NoRedirect(),delegateQueue:nil)
        defer { session.invalidateAndCancel() }
        let (data, response) = try await session.data(for:r)
        struct Result: Decodable {
            struct Choice: Decodable {
                struct Message: Decodable { let content: String }
                let message: Message
            }
            let choices: [Choice]
        }
        struct Proposal: Decodable { let Title, Date, Time: String; let Category: Int }
        let decoder = JSONDecoder()
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let content = try decoder.decode(Result.self,from:data).choices.first?.message.content else {
            throw Failure(message:"DeepSeek 解析失败，请检查网络、模型和密钥。")
        }
        let draft = try decoder.decode(Proposal.self,from:Data(content.utf8))
        let item = Item(Title:draft.Title,Date:draft.Date,Time:draft.Time,Category:draft.Category)
        try LocalStore.validate(item)
        return item
    }
}

#if STORE_TEST
@main struct LocalStoreCheck {
    static func main() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:dir) }
        let db = LocalStore(directory:dir)
        let password = UUID().uuidString
        _ = try await db.login("test_a",password:password,register:true)
        try await db.save(Item(Title:"写作",Date:"2026-12-26",Time:"19:30"))
        let first = try await db.list()
        precondition(first.count == 1)
        var changed = first[0]; changed.Status = 2
        try await db.save(changed)
        do { try await db.save(first[0]); fatalError("stale write") } catch {}
        await db.logout()
        do { _ = try await db.list(); fatalError("missing login") } catch {}
        _ = try await db.login("test_b",password:password,register:true)
        let other = try await db.list()
        precondition(other.isEmpty)
        do { try await db.save(first[0],delete:true); fatalError("cross-account delete") } catch {}
        let reopened = LocalStore(directory:dir)
        do { _ = try await reopened.login("test_a",password:"bad-password",register:false); fatalError("login") } catch {}
        _ = try await reopened.login("test_a",password:password,register:false)
        let saved = try await reopened.list()
        precondition(saved.count == 1 && saved[0].Status == 2 && saved[0].Version == 2)
        try await reopened.save(saved[0],delete:true)
        let legacy = Item(Title:"导入",Date:"2026-12-27")
        let invalid = try JSONEncoder().encode([legacy,Item()])
        do { try await reopened.importData(invalid); fatalError("invalid import") } catch {}
        let valid = try JSONEncoder().encode([legacy])
        try await reopened.importData(valid)
        do { try await reopened.importData(valid); fatalError("duplicate import") } catch {}
        let after = try await reopened.list()
        precondition(after.count == 1 && after[0].Title == "导入")
        print("SQLite account, task, restart, isolation, conflict and atomic import checks passed")
    }
}
#endif

// One revocable capability per local account. Never persist the bearer token here.
extension LocalStore {
    private static func digest(_ token: String) -> String {
        Data(SHA256.hash(data: Data(token.utf8))).base64EncodedString()
    }

    func grantMCP(scope: Int) throws -> String {
        let uid = try user()
        if scope == 0 {
            try execute("DELETE FROM mcp_grants WHERE owner=?", [uid])
            return ""
        }
        var bytes = [UInt8](repeating: 0, count: 32)
        guard (1...3).contains(scope), SecRandomCopyBytes(kSecRandomDefault, 32, &bytes) == errSecSuccess
        else { throw storageError }
        let token = Data(bytes).base64EncodedString()
        try execute("INSERT INTO mcp_grants(owner,digest,scope) VALUES(?,?,?) ON CONFLICT(owner) DO UPDATE SET digest=excluded.digest,scope=excluded.scope",
                    [uid, Self.digest(token), String(scope)])
        return token
    }

    // Dedicated MCP connection. Authorize and operate inside one transaction, without suspension.
    func withGrant<T>(_ token: String, minimum: Int, _ body: (isolated LocalStore, Int) throws -> T) throws -> T {
        let denied = Failure(message: "请在 Dayleaf 中检查 MCP 授权和操作权限。")
        guard owner == nil, token.utf8.count == 44 else { throw denied }
        try open()
        try execute(minimum > 1 ? "BEGIN IMMEDIATE" : "BEGIN")
        defer { owner = nil }
        do {
            guard let row = try query("SELECT owner,scope FROM mcp_grants WHERE digest=?", [Self.digest(token)]).first,
                  let uid = Int64(row[0]), let scope = Int(row[1]), scope >= minimum else { throw denied }
            owner = uid
            let result = try body(self, scope)
            try execute("COMMIT")
            return result
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
    }

    func insertedID() -> Int64 { sqlite3_last_insert_rowid(db) }
}
