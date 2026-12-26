# Dayleaf · 日序

个人日历、每日待办与任务看板。此分支使用账号登录，共用一个 MySQL 实例。Go 服务向浏览器提供 React 界面和同源 API。旧版 Mac 应用继续使用自己的 SQLite 文件。

## Mac 上启动

安装并启动 Docker Desktop，等引擎就绪。下载整套项目并解压，在包含 start.sh 的目录打开终端。如果使用 Git，可以在空目录执行以下命令。

```sh
git clone --branch fullstack --single-branch https://github.com/leserein6/Dayleaf.git Dayleaf-Fullstack
cd Dayleaf-Fullstack
sh start.sh
```

如果已经解压到项目目录，只执行最后一行。首次构建需要联网拉取镜像和依赖，不需要另装 MySQL、Node 或 Go。脚本在本机生成 .env，启动数据库和应用，打印邀请码并打开 http://127.0.0.1:17363 。首次选择“创建账号”，输入用户名、密码和终端显示的邀请码。请保管密码，目前没有邮件找回。之后直接登录。

- 重新启动用 sh start.sh，停止用 docker compose stop，查看服务用 docker compose ps 和 docker compose logs app。
- 密钥和邀请码只放在本机 .env，请备份并避免分享。不要把 .env 提交到仓库。数据库初始化后不要直接改 DB_PASSWORD，已有数据库账号的密码不会随配置自动更新。
- MySQL 数据放在 Compose 命名卷 dayleaf-db，卷名前缀取决于项目目录。更换目录可能创建新卷。请勿删除卷。数据库仅在容器网络提供服务。
- 备份到项目外的私有目录可执行下方命令，每次生成新文件。

```sh
(umask 077; docker compose exec -T db sh -c 'MYSQL_PWD="$MYSQL_PASSWORD" mysqldump --no-tablespaces --single-transaction -u dayleaf dayleaf' > "$HOME/dayleaf-$(date +%Y%m%d-%H%M%S).sql")
```

## 从单机版导入日程

先退出旧应用，备份 ~/Library/Application Support/Dayleaf 目录。登录新版，确认左侧显示的是目标账号。以下命令用 Mac 的 sqlite3 只读导出旧任务，不修改旧数据库。

```sh
(umask 077; set -C; sqlite3 -readonly -json "$HOME/Library/Application Support/Dayleaf/tasks.sqlite" 'SELECT title AS Title,date AS Date,time AS Time,category AS Category,status AS Status FROM tasks ORDER BY id' > "$HOME/Dayleaf-legacy.json")
```

选择侧栏“导入旧版日程”，选取个人主目录中的 Dayleaf-legacy.json，核对账号和数量后确认。每个账号只能成功导入一次，最多一万条、8 MB。导入追加到现有记录，不做内容去重。旧版无数据时无需导入。导出文件包含个人日程，请妥善保管。早期网页原型的浏览器存储不在此迁移范围。

## 手机与电脑同步

两台设备需访问同一服务，登录同一个账号。切回页面和每 15 秒刷新一次。编辑时保留记录版本，如果其他设备先改了，关闭编辑框，刷新后重新编辑。任务按日期和当地钟表时间展示，不转换时区。

默认只有本机可访问。要在自己的设备之间使用，可以通过 [Tailscale Serve](https://tailscale.com/docs/reference/tailscale-cli/serve) 在个人私网建立 HTTPS 入口。需要先在 Mac 和手机登录同一私网，并在 Mac 启用 Tailscale CLI。确保私网访问权限只覆盖预期设备。

1. Mac 上运行 tailscale serve --bg http://127.0.0.1:17363 ，按提示启用 HTTPS。
2. 把输出的 HTTPS 根地址写入 .env 的 PUBLIC_ORIGIN，例如 PUBLIC_ORIGIN=https://mac.example.ts.net ，不要带末尾斜杠。
3. 再运行 sh start.sh。此后手机与电脑都用这个 HTTPS 地址访问。Mac 必须保持开机、联网且服务运行。不要把数据库端口暴露到公网。

也可以使用自己的 HTTPS 反向代理，将根路径转发到 127.0.0.1:17363，保留浏览器 Origin 请求头并配置对应的 PUBLIC_ORIGIN。当前版本适合个人和受邀用户使用，未做公网生产验收。

## DeepSeek

可选。填写 .env 的 DEEPSEEK_API_KEY 后运行 sh start.sh，可用 DEEPSEEK_MODEL 覆盖默认模型 deepseek-v4-flash。所有受邀账号共用服务端 API 额度。点击“解析为草稿”时发送输入文字、服务端日期和解析规则，确认保存前不会写入任务。默认服务端时区为 Asia/Shanghai。没有密钥时可以正常管理日程。

## 开发与验证

采用单个 Go 模块，按职责分文件。main.go 装配 HTTP 路由，auth.go 处理 bcrypt 密码校验、JWT Cookie 和可撤销会话。tasks.go 包含任务规则、应用服务和仓储接口，mysql.go 实现按用户隔离的持久化和事务导入，planner.go 实现 DeepSeek 适配。main.tsx 与 style.css 是前端入口。数据库启动时创建缺失的表，未来表结构变更需增加迁移脚本。

使用 Go 1.25、Node 22 和 MySQL 8.4。前端资源须先构建，Go 会将它们嵌入可执行文件。

```sh
npm ci
npm run build
go test ./...
go vet ./...
```

在独立测试数据库创建 dayleaf 库及同名用户，授予该库权限。设置 DB_ADDR 和 DB_PASSWORD 后执行 DAYLEAF_TEST=1 go test -count=1 -v ./... 运行 MySQL 集成测试。测试创建临时账号并在结束时清理，勿指向日常使用的库。模拟 DeepSeek 测试无需 API Key。

会话有效期 7 天，退出只撤销当前设备会话。服务器实例每分钟最多接受 20 次登录或注册尝试、10 次 AI 解析请求。未提供离线写入、系统通知、自动重复任务或多人共享日历。
