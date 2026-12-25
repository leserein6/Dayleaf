# Dayleaf · 日序

个人日历、每日待办和看板。React + TypeScript 负责交互，Go 内嵌前端资源并提供本机 API，SQLite 保存任务。默认离线运行，无需账号。界面在默认浏览器中打开。

## 在 Mac 上从源码启动

准备 Go 1.24.4 或更新版本、Node.js 22 或更新版本（含 npm）。首次构建需要联网下载依赖。在项目根目录执行以下命令。

```sh
npm ci
npm run build
go test ./...
go build -o dayleaf .
./dayleaf
```

启动后打开 http://127.0.0.1:17362 。关闭页面后服务仍在运行，从左侧栏点击“退出 Dayleaf”即可停止。修改前端后重新执行 npm run build 和 go build，再重新启动。

## 直接使用预编译包

将 Dayleaf.app 放到“应用程序”，双击启动。预编译包未经过 Apple 开发者签名和公证。如果系统拦截，建议按上面的步骤从源码构建，无需修改系统安全设置。

## 数据与备份

- Mac 数据库位于 ~/Library/Application Support/Dayleaf/tasks.sqlite 。退出后复制该文件即可备份。恢复前先退出并备份现有数据库。
- 使用 Mac 系统时区。主题保存在当前浏览器。旧网页原型中的日程不会自动导入。
- 服务只监听本机 IPv4 回环地址。数据库未额外加密，本机程序可能访问数据。没有云端同步。
- 点击日期查看待办，双击空白日期新建任务。跨日期拖动改期，在日视图拖动到某个整点改时间，在看板拖动改变状态。

## 可选的 DeepSeek 录入

先退出已运行的 Dayleaf。在 Mac 默认 zsh 终端进入项目目录，执行以下命令。输入密钥时终端不回显，按回车继续。

```zsh
read -rs 'DEEPSEEK_API_KEY?DeepSeek API Key: '
echo
export DEEPSEEK_API_KEY
./dayleaf
unset DEEPSEEK_API_KEY
```

如果使用应用包，把上方的 ./dayleaf 换成 /Applications/Dayleaf.app/Contents/MacOS/Dayleaf 。密钥从服务进程环境变量读取，不要写进源码或 Git。可以在启动前通过 DEEPSEEK_MODEL 环境变量指定模型，默认 deepseek-v4-flash。

侧栏点“DeepSeek 录入”，输入一句话，例如“明晚七点看书”，点“解析为草稿”。仅发送当前输入、系统日期与解析规则，不上传任务列表。调用可能产生 API 费用。核对草稿后点击保存。

## 开发入口

- main.tsx 和 style.css 提供界面与交互。npm run build 执行类型检查和打包。
- main.go 中的 routes 处理任务读写与请求校验，store 初始化 SQLite，Planner 接口用于更换解析服务。
- main_test.go 覆盖数据库重开、增删改、输入校验、写请求校验和模拟模型响应。测试不需要真实 API Key。
