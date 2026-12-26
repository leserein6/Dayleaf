# Dayleaf · 日序｜macOS 原生版

native-mac 分支使用 SwiftUI 和 AppKit 渲染界面。Swift 客户端通过 URLSession 访问 Go API，服务端连接 MySQL 8.4。本分支的 Go 服务不提供网页。客户端没有 WebView，也不需要 Node.js。

## 首次在 Mac 运行

客户端最低系统版本为 macOS 13.0，包括 Ventura 13.7.8。源码构建需要带 macOS 13 或更新 SDK 的 Apple 命令行开发工具。先在终端运行 xcrun --find swiftc。如果提示缺失，运行 xcode-select --install 并等安装完成。

**Ventura 用户先确认后端运行位置。** [Docker Desktop 官方版本说明](https://docs.docker.com/desktop/release-notes/)已结束 macOS 13 支持。以下三条路径任选其一。

- 已有运行中的本机服务，直接使用下方“已有 Dayleaf 数据”中的两行命令，只编译、打开客户端。
- 已有远程服务，使用相同的客户端命令，在登录页填写自己的 HTTPS 根地址。Mac 不需要 Docker。可以在受支持的 Linux 主机上运行 sh start.sh 部署后端，再配置 HTTPS 反向代理。
- Mac 已有可正常工作的 Docker Desktop，运行 docker info 确认引擎可用。全新部署可继续下面的步骤。不要为了启动客户端而安装不受支持的旧版 Docker Desktop。

解压源码，在包含 start.sh 的目录打开终端，运行以下命令。

```sh
sh start.sh
```

也可以通过 Git 获取本分支。

```sh
git clone --branch native-mac --single-branch https://github.com/leserein6/Dayleaf.git Dayleaf-Native
cd Dayleaf-Native
sh start.sh
```

第一次需要网络下载镜像及依赖。脚本在项目目录创建私有 .env，启动数据库和 Go 服务，打印 INVITE_CODE，然后在本机编译、临时签名并打开 build/Dayleaf.app。首次使用点击“创建账号”，填写终端显示的邀请码。密码要求 10–72 字节。没有邮件找回，请妥善保管。

- 常用启动方式为双击 build/Dayleaf.app。需先确保 Docker 服务运行，若之前已停止，先在项目目录运行 docker compose start。
- 可把应用复制到“应用程序”。新版编译后需重新复制。程序不保存密码，完全退出后需要重新登录。菜单栏图标仍在时应用还在运行。
- 使用 Command + N 新建，Command + R 刷新。月历双击日期新建，拖动任务可改期，日视图拖到具体整点，拖到看板列可改状态。侧栏可以切换外观和分类。
- 退出登录仅撤销当前设备会话。退出客户端不停止数据库。在项目目录运行 docker compose stop 停止后台。在项目目录运行 docker compose ps 或 docker compose logs app 排查连接错误。
- 本地签名不等于 Apple 开发者签名或公证。不建议关闭系统安全保护。优先在自己的 Mac 从源码编译。

## 已有 Dayleaf 数据

**若此前已经运行 fullstack 并创建了账号，直接复用该服务。** 先确认旧版服务正在运行，只在新目录执行以下两行，不要再启第二套数据库。

```sh
sh build-mac.sh
open build/Dayleaf.app
```

默认连接 http://127.0.0.1:17363 。可在登录页展开“服务器地址”指定自己信任的 HTTPS 根地址，需与服务端 PUBLIC_ORIGIN 完全一致。不要输入陌生服务器地址。使用原账号登录即可。两个目录默认会产生两个独立的 Docker 数据卷，同一端口也不能同时绑定两次。

如果此前使用最早的单机 SQLite 版本，先退出旧应用并备份 ~/Library/Application Support/Dayleaf 目录，再从终端执行以下只读导出。

```sh
(umask 077; set -C; sqlite3 -readonly -json "$HOME/Library/Application Support/Dayleaf/tasks.sqlite" 'SELECT title AS Title,date AS Date,time AS Time,category AS Category,status AS Status FROM tasks ORDER BY id' > "$HOME/Dayleaf-legacy.json")
```

确认已登录目标账号，左侧点“导入旧版日程”，选个人主目录的 Dayleaf-legacy.json。核对数量再确认。每个账号只能成功导入一次，最多一万条、8 MB。导入会追加任务，导出的 JSON 包含个人日程，妥善保管。最初网页原型的浏览器数据不包括在内。

## 服务配置

- 默认仅本机访问。MySQL 保存任务、用户与会话，数据在 Compose 命名卷 dayleaf-db。保留项目目录和 .env，不要删除卷，也不要直接更改已有库的 DB_PASSWORD。
- 使用自己的 HTTPS 反向代理时，转发至本机 17363 端口，保留 Origin 请求头。在 .env 中配置 PUBLIC_ORIGIN 为 HTTPS 根地址，不带末尾斜杠。重启服务后在各客户端输入同一根地址。每 15 秒以及窗口重新激活时刷新，过期写入返回冲突。
- 可选 DeepSeek。在服务端 .env 写入 DEEPSEEK_API_KEY 后运行 docker compose up -d。在客户端刷新，点“DeepSeek 录入”。解析只发送输入、日期及解析规则，用户核对后保存。按模型用量计费，所有受邀账号共用服务端密钥。
- 备份数据库可以使用下方命令。备份位于用户主目录，含私密数据。

```sh
(umask 077; docker compose exec -T db sh -c 'MYSQL_PWD="$MYSQL_PASSWORD" mysqldump --no-tablespaces --single-transaction -u dayleaf dayleaf' > "$HOME/dayleaf-$(date +%Y%m%d-%H%M%S).sql")
```

## 开发

Dayleaf.swift 定义应用生命周期、会话、任务数据与服务调用，PlannerViews.swift 定义 SwiftUI 窗口和编辑器。build-mac.sh 使用系统 SDK 编译 arm64 和 x86_64 两个架构，核对最低版本并合并为通用应用。main.go 只提供 /health 和 /api/ 路由，auth.go 负责账号与会话，tasks.go 包含任务规则，mysql.go 实现持久化，planner.go 调用 DeepSeek。Docker 仅运行 Go 和 MySQL。

验证后端使用 Go 1.25，执行 go test ./... 和 go vet ./...。在独立测试库中配置 DB_ADDR、DB_PASSWORD 后用 DAYLEAF_TEST=1 go test -count=1 ./... 跑 MySQL 集成测试。

一项任务仍对应一个日期和可选时间。本版暂不含多段排期、重复提醒、离线写入和 iOS 客户端。
