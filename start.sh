#!/bin/sh
set -eu
cd "$(dirname "$0")"
if [ "$(uname)" = Darwin ] && [ "${1:-}" != "--server" ]; then
  sh build-mac.sh
  open build/Dayleaf.app
  exit 0
fi
docker info >/dev/null || { echo "请先启动 Docker Desktop"; exit 1; }
umask 077
if [ ! -f .env ]; then
  (set -C
   printf 'DB_PASSWORD=%s\nJWT_SECRET=%s\nINVITE_CODE=%s\nDEEPSEEK_API_KEY=\n' "$(openssl rand -hex 24)" "$(openssl rand -hex 32)" "$(openssl rand -hex 8)" > .env)
fi
docker compose up -d --build --wait
echo '注册邀请码仅供本人或受邀者使用'
grep '^INVITE_CODE=' .env
site=$(sed -n 's/^PUBLIC_ORIGIN=//p' .env)
site=${PUBLIC_ORIGIN:-${site:-http://127.0.0.1:17363}}
echo "$site"
