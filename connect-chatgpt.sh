#!/bin/sh
# Run with "sh connect-chatgpt.sh <account number> [tunnel_id]".
set -eu
umask 077
case "${1:-}" in ''|*[!0-9]*) echo "用法: sh connect-chatgpt.sh 账号编号 [tunnel_id]" >&2; exit 2;; esac
config="$HOME/Library/Application Support/Dayleaf/Local/dayleaf-mcp-$1.json"
[ -r "$config" ] || { echo "请先在 Dayleaf 生成配置，并核对文件名里的编号。" >&2; exit 1; }
if [ "${2:-}" = --stdio ]; then
    unset CONTROL_PLANE_API_KEY
    DAYLEAF_MCP_TOKEN=$(/usr/bin/plutil -extract mcpServers.dayleaf.env.DAYLEAF_MCP_TOKEN raw -o - "$config")
    export DAYLEAF_MCP_TOKEN
    exec /Applications/Dayleaf.app/Contents/MacOS/dayleaf-mcp
fi
[ -x /Applications/Dayleaf.app/Contents/MacOS/dayleaf-mcp ] || { echo "请把 Dayleaf.app 放进应用程序目录。" >&2; exit 1; }
command -v tunnel-client >/dev/null || { echo "请先安装 OpenAI tunnel-client 并加入 PATH。" >&2; exit 1; }
profile="dayleaf-$1"
if [ -n "${2:-}" ]; then
    case "$2" in tunnel_*) ;; *) echo "需要 tunnel_ 开头的隧道 ID。" >&2; exit 2;; esac
    launcher="$HOME/.dayleaf-connector"
    mkdir -p "$launcher"
    cp "$0" "$launcher/launch.sh"
    case "$launcher" in *" "*) echo "主目录含空格，请按官方指引手动设置命令。" >&2; exit 2;; esac
fi
if [ -z "${CONTROL_PLANE_API_KEY:-}" ]; then
    printf '输入 OpenAI 隧道运行密钥（不回显）: ' >&2
    old=$(stty -g)
    trap 'stty "$old"' EXIT
    trap 'exit 1' INT TERM HUP
    stty -echo
    IFS= read -r CONTROL_PLANE_API_KEY
    stty "$old"
    trap - EXIT INT TERM HUP
    printf '\n' >&2
    export CONTROL_PLANE_API_KEY
fi
if [ -n "${2:-}" ]; then
    tunnel-client init --sample sample_mcp_stdio_local --profile "$profile" --tunnel-id "$2" \
        --mcp-command "/bin/sh $launcher/launch.sh $1 --stdio"
fi
tunnel-client doctor --profile "$profile" --explain
exec tunnel-client run --profile "$profile"
