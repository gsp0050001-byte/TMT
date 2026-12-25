#!/usr/bin/env bash
set +x
set -euo pipefail
cd "$(dirname "$0")"
umask 077
docker compose version >/dev/null
case "${1:-}" in
  init)
    [[ ! -e .env && ! -e .env.private ]] || { echo 'Existing configuration found. Use start.'; exit 1; }
    ip=${2:?Supply public IPv4}
    host=$(python3 - "$ip" <<'PY'
import ipaddress,sys
ip=ipaddress.IPv4Address(sys.argv[1])
if not ip.is_global or ip.is_multicast: sys.exit('Use a public IPv4 address')
print('tmt-'+str(ip).replace('.','-')+'.sslip.io')
PY
)
    getent ahostsv4 "$host" | awk -v ip="$ip" '$1==ip {ok=1} END{exit !ok}' || { echo "DNS check failed for $host"; exit 1; }
    command -v ss >/dev/null
    if [[ -n "$(ss -Hlt 'sport = :80 or sport = :443')" ]]; then
      echo 'Ports in use. Keep existing proxy and configure a separate virtual host.'
      exit 1
    fi
    code=tmt_$(openssl rand -hex 32)
    key=$(openssl rand -hex 32)
    hash=$(printf %s "$code" | sha256sum | cut -d' ' -f1)
    printf 'TMT_HOST=%s\n' "$host" >.env
    printf 'MARKET_DEVICE_HASHES=%s\nUPSTOX_VAULT_KEY=%s\n' "$hash" "$key" >.env.private
    printf 'Server https://%s\nSave this private device code now: %s\n' "$host" "$code"
    ;;
  start)
    docker compose up -d --build --wait
    ;;
  token)
    read -rsp 'Upstox token: ' token
    printf '\n'
    [[ -n "$token" ]] || exit 1
    docker compose stop api
    trap 'docker compose start api' EXIT
    printf %s "$token" | docker compose run --rm --no-deps -T api node store-token.mjs
    unset token
    ;;
  check)
    host=$(cut -d= -f2 .env)
    curl -fsS --max-time 10 "https://$host/health"
    echo
    [[ "$(curl -sS --max-time 10 -o /dev/null -w '%{http_code}' "https://$host/live")" == 403 ]]
    echo 'HTTPS works and anonymous feed access is blocked.'
    ;;
  *) echo 'Usage: ./setup.sh init PUBLIC_IPV4 | start | token | check'; exit 1;;
esac
