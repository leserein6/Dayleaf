# Dayleaf · 日序 2.3

SwiftUI 原生客户端，支持 macOS 13.0 以上的 Apple 芯片和 Intel Mac。默认使用系统自带的 SQLite，日历、待办、看板和本机账号离线可用。无需安装 MySQL、Docker、Go、Node.js，也不启动本机 Web 服务。

## 第一次打开

- **预编译应用** 在 GitHub Actions 最近一次成功的 Dayleaf macOS 构建中下载 Dayleaf-macOS，依次解压外层压缩包和 Dayleaf.zip，把 Dayleaf.app 放入“应用程序”。目前使用临时签名，未经 Apple 开发者签名和公证。如遇系统拦截，建议改为在本机从源码编译。
- **源码编译** 安装 Apple 命令行工具。若 xcrun --find swiftc 提示找不到编译器，先运行 xcode-select --install 并等安装完成。解压后，在包含 start.sh 的目录打开终端执行以下命令。

```sh
sh start.sh
```

脚本会编译并打开 build/Dayleaf.app。以后可以直接双击。也可以用 Git 获取源码。

```sh
git clone --branch native-mac --single-branch https://github.com/leserein6/Dayleaf.git Dayleaf-Native
cd Dayleaf-Native
sh start.sh
```

在登录页选择「本机 SQLite」，点「首次使用？创建账号」。用户名为 3–32 位英文字母、数字或下划线，密码至少 10 个字符且不超过 72 字节。无需邀请码。当前没有密码找回功能。再次启动时会记住上次成功登录的存储模式。

Command + N 新建任务，Command + R 刷新，月历双击空白日期新建。拖动任务可改期，日视图可拖到整点，看板可拖动改变状态。菜单栏支持快速打开今日任务。每条任务有一个日期和可选时间。

## 用 AI 录入日程

1. 先把 Dayleaf.app 放到“应用程序”，用「本机」账号登录。在「文件 → MCP 授权…」选择权限并生成配置。访达会选中 dayleaf-mcp-编号.json。仅查看用「仅查询」，代录选「查询、新增和修改」，删除需要单独选择最高权限。
2. 本机 stdio 客户端可将文件中的 dayleaf 条目合并到自己的 mcpServers 配置并重新启动。配置含明文令牌，不要发给聊天机器人、提交到 Git 或公开分享。每个账号只保留一个有效令牌，重新生成会替换旧令牌。退出应用后授权仍有效，在同一菜单可以撤销。撤销不会清除旧配置文件，请自行移除客户端中的副本。
3. 先问“列出今天的待办”，再试“明天 19:30 添加一条学习任务，复习 Go”。切回应用或按 ⌘R 查看结果。日程数据会返回给获授权的客户端及其模型。写入直接生效，建议在客户端开启写入确认。不要盲目重试创建请求。

### 可选接入 ChatGPT 网页版

ChatGPT 需要远程连接。仓库提供 connect-chatgpt.sh，按 [OpenAI Secure MCP Tunnel 指南](https://developers.openai.com/api/docs/guides/secure-mcp-tunnels) 创建个人隧道、关联目标工作区、安装适合本机的 tunnel-client 并准备运行密钥。仅在账号支持且自己独享的工作区使用。隧道内所有调用方共用所选 Dayleaf 账号的权限。无需公开数据库或开放入站端口。

在项目目录打开终端。假如文件名是 dayleaf-mcp-1.json，首次运行以下命令，替换示例编号和隧道 ID。按终端提示输入隧道密钥，勿将密钥写进命令。脚本会将启动器放在 ~/.dayleaf-connector 下。

```sh
sh connect-chatgpt.sh 1 tunnel_替换为实际ID
```

保持 Mac 唤醒并让命令继续运行。在 [ChatGPT 插件](https://chatgpt.com/plugins) 添加自定义 MCP 服务器，连接方式选 Tunnel，选择对应隧道并审核权限。以后用 sh connect-chatgpt.sh 1 启动，按 Control+C 停止。重新授权后重启连接并刷新工具列表。若无 Tunnel 选项，先使用本机 stdio 客户端。

### 接口和验证

MCP.swift 实现标准输入输出上的 JSON-RPC，使用独立的 LocalStore 连接，每次操作在同一事务中校验授权并读写。仅支持本机 SQLite。无需配置 DeepSeek。

- list_tasks 可选日期和状态，get_schedule 查询指定日期。get_free_time 根据 minutes 估算每项定时任务的持续时间，含已完成任务及跨午夜占用，忽略无时间任务。
- create_task 必填 title 和 date。update_task、complete_task、delete_task 需要最近一次查询的 id 和 version。删除另需 confirm 为 true，由调用客户端负责征得用户确认。
- DAYLEAF_TEST=1 sh build-mac.sh 在临时库执行权限、撤销、跨午夜、过期版本和增删改查测试。打包后检查 stdio 握手。第三方客户端及实际隧道需在本机另行连接验证。

## 数据归属与备份

| 模式 | 账号与日程 | 网络 | 跨设备 |
|---|---|---|---|
| 本机 SQLite | 保存在当前 Mac 用户的应用支持目录 | 手动操作无需网络 | 不自动同步 |
| 服务器 | 原有 Go API 和 MySQL | 需要连接服务 | 同一服务器、同一账号可同步 |

本机数据库文件为 `~/Library/Application Support/Dayleaf/Local/dayleaf.sqlite`。在访达按 Shift + Command + G，粘贴 `~/Library/Application Support/Dayleaf/Local` 可定位。备份前撤销授权，停止 MCP 客户端并按 Command + Q 完全退出，再复制数据库文件，勿打包含令牌的 JSON。恢复前先备份当前文件夹。不要直接复制正在使用的数据库文件。

同一 Mac 用户下的多个 Dayleaf 本机账号共享一个 SQLite 文件，应用按账号区分日程。密码以独立随机盐和 PBKDF2 派生结果保存。数据库内容没有额外加密，能读取文件的人也能查看任务文本。请保护好 Mac 登录账号与备份。

升级不会修改 MySQL 数据或旧 SQLite 文件。本机和服务器是两个独立的数据源，同名账号也不互通。若以前使用服务器账号，请在登录页选择「服务器」并填写原地址。退出登录后可切换模式。

## 从最早的单机版导入

先在旧应用按 Command + Q 退出并备份旧数据库。只有最早的 tasks.sqlite 适用于下面的只读导出命令。

```sh
(umask 077; set -C; sqlite3 -readonly -json "$HOME/Library/Application Support/Dayleaf/tasks.sqlite" 'SELECT title AS Title,date AS Date,time AS Time,category AS Category,status AS Status FROM tasks ORDER BY id' > "$HOME/Dayleaf-legacy.json")
```

确认已登录目标账号，点击侧栏「导入旧版日程」，选择主目录里的 Dayleaf-legacy.json。核对账号和数量再确认。每个账号仅能成功导入一次，最多一万条、8 MB。内容追加到已有任务，失败回滚。导出的 JSON 包含个人日程，请妥善保管。

## DeepSeek 可选录入

本机模式使用应用进程中的 DEEPSEEK_API_KEY，仅点击「生成草稿」时发送输入文字、日期和解析规则。不会发送整个任务列表。模型调用可能产生费用。未配置密钥也可手动录入。

若已把 Dayleaf.app 放进“应用程序”，先完全退出 Dayleaf，在 Mac 的 zsh 中执行以下命令。密钥输入时不回显，不写入项目或 SQLite。关闭应用后环境变量随子进程退出清除。

```zsh
(
  read -rs 'DEEPSEEK_API_KEY?DeepSeek API Key: '
  echo
  export DEEPSEEK_API_KEY
  /Applications/Dayleaf.app/Contents/MacOS/Dayleaf
)
```

从源码运行时把路径换成 ./build/Dayleaf.app/Contents/MacOS/Dayleaf 。服务器模式继续使用服务端的密钥。两种模式都先显示草稿，确认保存后才写入数据库。

## 可选的服务器模式

如果已有服务，只需选择「服务器」登录。默认地址为 http://127.0.0.1:17363 。外部服务器使用自己信任的 HTTPS 根地址，需与服务端 PUBLIC_ORIGIN 一致。多设备访问同一个服务器时每 15 秒和回到窗口时刷新。不要把 MySQL 端口公开到互联网。

如需新建共享后端，在已安装 Docker Engine 和 Compose 的主机执行 sh start.sh --server。此命令会生成 .env，启动 Go 和 MySQL 并显示服务器注册邀请码。不要把 .env 提交到 Git。MySQL 持久化到 Compose 命名卷 dayleaf-db，请保留原项目目录、卷和 .env。默认仅绑定主机回环地址，远程访问需要自行配置 HTTPS 反向代理。macOS Ventura 本机模式无需这一段部署。

## 开发与测试

- Dayleaf.swift 管理应用状态、会话和读写分派，PlannerViews.swift 提供原生视图。
- LocalStore.swift 使用 Swift actor 串行访问 SQLite，写入时检查账号和版本，导入在一个事务中执行。LocalAI 处理可选的本机草稿生成。
- 使用 DAYLEAF_TEST=1 sh build-mac.sh 在临时目录验证本机账号、数据隔离、增删改、冲突、持久化和导入。GitHub Actions 在打包前执行同一组检查，并校验 arm64 和 x86_64 的最低系统版本。
- 可选后端运行 go test ./... 与 go vet ./...。独立 MySQL 测试库配置 DB_ADDR 和 DB_PASSWORD 后，执行 DAYLEAF_TEST=1 go test -count=1 ./...。勿指向日常使用的数据库。
