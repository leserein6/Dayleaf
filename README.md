# Dayleaf · 日序 2.2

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

## 数据归属与备份

| 模式 | 账号与日程 | 网络 | 跨设备 |
|---|---|---|---|
| 本机 SQLite | 保存在当前 Mac 用户的应用支持目录 | 手动操作无需网络 | 不自动同步 |
| 服务器 | 原有 Go API 和 MySQL | 需要连接服务 | 同一服务器、同一账号可同步 |

本机数据库文件为 `~/Library/Application Support/Dayleaf/Local/dayleaf.sqlite`。在访达按 Shift + Command + G，粘贴 `~/Library/Application Support/Dayleaf/Local` 可定位。备份时按 Command + Q 完全退出，再复制整个 Local 文件夹。恢复前先备份当前文件夹。不要直接复制正在使用的数据库文件。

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
