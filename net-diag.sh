#!/usr/bin/env bash
#
# net-diag.sh - 网络一键诊断
# 用法:
#   net-diag.sh                    标准诊断: 接口状态→网关→DNS→外网
#   net-diag.sh -t example.com     额外对指定目标做 trace 路由追踪
#   net-diag.sh --help             帮助
#
set -u

USE_COLOR="auto"
TRACE_TARGET=""

print_help() {
    cat <<'EOF'
net-diag.sh - 网络一键诊断
用法:
  net-diag.sh                  标准诊断（接口→网关→DNS→外网连通）
  net-diag.sh -t example.com   额外做路由追踪
  net-diag.sh -n               禁用颜色
  net-diag.sh --help           帮助
EOF
    exit 0
}

while [ $# -gt 0 ]; do
    case "$1" in
        -t) TRACE_TARGET="${2:-}"; shift ;;
        -n) USE_COLOR="off" ;;
        -h|--help) print_help ;;
        *) echo "未知参数: $1 (见 --help)" >&2; exit 2 ;;
    esac
    shift
done

if [ "$USE_COLOR" = "auto" ] && [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then
    RED=$'\033[31m'; GRN=$'\033[32m'; YEL=$'\033[33m'; BOLD=$'\033[1m'; RST=$'\033[0m'
else
    RED=""; GRN=""; YEL=""; BOLD=""; RST=""
fi

ok()   { printf '%s[PASS]%s %s\n' "$GRN" "$RST" "$1"; }
fail() { printf '%s[FAIL]%s %s\n' "$RED" "$RST" "$1"; }
info() { printf '%s[SKIP]%s %s\n'  "$YEL" "$RST" "$1"; }
head_() { printf '\n%s[%s]%s\n' "$BOLD" "$1" "$RST"; }

# 1. 接口与 IP
head_ "1. 网络接口"
if command -v ip >/dev/null 2>&1; then
    ip -br addr 2>/dev/null || ip addr show 2>/dev/null | grep -E '^\d|inet'
elif command -v ifconfig >/dev/null 2>&1; then
    ifconfig 2>/dev/null | grep -E '^[a-z]|inet '
else
    info "无 ip/ifconfig 命令"
fi

# 2. 网关连通
head_ "2. 默认网关"
GW=""
if command -v ip >/dev/null 2>&1; then
    GW=$(ip route show default 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="via"){print $(i+1); exit}}')
elif [ -r /proc/net/route ]; then
    GW=$(awk 'NR>1 && $2=="00000000" {printf "%d.%d.%d.%d", strtonum("0x" substr($3,7,2)), strtonum("0x" substr($3,5,2)), strtonum("0x" substr($3,3,2)), strtonum("0x" substr($3,1,2)); exit}' /proc/net/route 2>/dev/null)
fi
if [ -n "$GW" ]; then
    if command -v ping >/dev/null 2>&1 && ping -c 1 -W 2 "$GW" >/dev/null 2>&1; then
        ok "网关 $GW 可达"
    else
        fail "网关 $GW 不可达"
    fi
else
    info "未找到默认网关"
fi

# 3. DNS 解析
head_ "3. DNS 解析"
DNS_OK=""
if command -v getent >/dev/null 2>&1; then
    getent hosts www.baidu.com >/dev/null 2>&1 && DNS_OK=1
elif command -v nslookup >/dev/null 2>&1; then
    nslookup www.baidu.com >/dev/null 2>&1 && DNS_OK=1
elif command -v host >/dev/null 2>&1; then
    host www.baidu.com >/dev/null 2>&1 && DNS_OK=1
fi
if [ "$DNS_OK" = 1 ]; then
    ok "DNS 解析正常 (www.baidu.com)"
else
    fail "DNS 解析失败"
fi

# 4. 外网连通
head_ "4. 外网连通"
PING_OK=""
if command -v ping >/dev/null 2>&1; then
    for t in 223.5.5.5 8.8.8.8; do
        ping -c 1 -W 2 "$t" >/dev/null 2>&1 && PING_OK="$t" && break
    done
fi
HTTP_OK=""
if command -v curl >/dev/null 2>&1; then
    curl -s --max-time 4 -o /dev/null -w '%{http_code}' http://connect.rom.miui.com/generate_204 2>/dev/null | grep -q 204 && HTTP_OK=1
fi
if [ -n "$PING_OK" ]; then
    ok "ICMP 可达 ($PING_OK)"
elif [ -n "$HTTP_OK" ]; then
    ok "HTTP 可达 (ICMP 可能被禁)"
else
    fail "外网不可达"
fi

# 5. 公网 IP
head_ "5. 公网 IP"
if command -v dig >/dev/null 2>&1; then
    pip=$(dig +time=2 +tries=1 +short myip.opendns.com @resolver1.opendns.com 2>/dev/null | grep -E '^[0-9]+\.' | head -1)
fi
[ -z "${pip:-}" ] && command -v curl >/dev/null 2>&1 && pip=$(curl -s --max-time 4 https://ifconfig.me 2>/dev/null)
if [ -n "${pip:-}" ]; then
    echo "$pip"
else
    info "无法获取公网 IP"
fi

# 6. 路由追踪（可选）
if [ -n "$TRACE_TARGET" ]; then
    head_ "6. 路由追踪 → $TRACE_TARGET"
    if command -v traceroute >/dev/null 2>&1; then
        traceroute -n -m 15 -w 2 "$TRACE_TARGET" 2>/dev/null || true
    elif command -v tracepath >/dev/null 2>&1; then
        tracepath -m 15 "$TRACE_TARGET" 2>/dev/null || true
    else
        info "无 traceroute/tracepath 命令"
    fi
fi

echo
printf '%s诊断完成%s\n' "$BOLD" "$RST"
