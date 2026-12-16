#!/usr/bin/env bash
#
# port-check.sh - 端口监听与连通性检查
# 用法:
#   port-check.sh                     列出本机所有监听端口
#   port-check.sh -p 22,80,443        检查指定本机端口是否被监听
#   port-check.sh -t host:22,80       检查远程主机端口连通性
#   port-check.sh --help              帮助
#
set -u

USE_COLOR="auto"
CHECK_LOCAL=""
CHECK_REMOTE=""

print_help() {
    cat <<'EOF'
port-check.sh - 端口监听与连通性检查
用法:
  port-check.sh                       列出本机所有监听端口
  port-check.sh -p 22,80,443          检查指定本机端口是否被监听
  port-check.sh -t host:22,80         检查远程主机端口连通性
  port-check.sh -n                    强制禁用颜色
  port-check.sh --help                帮助
EOF
    exit 0
}

while [ $# -gt 0 ]; do
    case "$1" in
        -p) CHECK_LOCAL="${2:-}"; shift ;;
        -t) CHECK_REMOTE="${2:-}"; shift ;;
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

ok()   { printf '%s[OK]%s %s\n'   "$GRN" "$RST" "$1"; }
fail() { printf '%s[FAIL]%s %s\n' "$RED" "$RST" "$1"; }
info() { printf '%s[INFO]%s %s\n' "$YEL" "$RST" "$1"; }

# ---------- 列出监听端口 ----------
list_listeners() {
    printf '%s\n' "$BOLD[本机监听端口]$RST"
    if command -v ss >/dev/null 2>&1; then
        ss -tulnp 2>/dev/null | awk 'NR==1 || /LISTEN|LISTENING/' || true
    elif command -v netstat >/dev/null 2>&1; then
        netstat -tulnp 2>/dev/null | grep -i listen || netstat -an 2>/dev/null | grep -i listen
    else
        info "无 ss/netstat 命令, 无法列出"
    fi
}

# ---------- 检查本机端口是否监听 ----------
check_local_port() {
    local port=$1 listening=""
    if command -v ss >/dev/null 2>&1; then
        listening=$(ss -tlnH 2>/dev/null | awk -v p=":$port" '$4 ~ p"$"' | head -1)
    elif command -v netstat >/dev/null 2>&1; then
        listening=$(netstat -tln 2>/dev/null | awk -v p=":$port\$" '$4 ~ p' | head -1)
    fi
    if [ -n "$listening" ]; then
        ok "本机端口 $port 正在监听"
    else
        fail "本机端口 $port 无监听"
    fi
}

# ---------- 检查远程主机端口连通性 ----------
check_remote_port() {
    local host=$1 port=$2 opened=""
    # 优先 bash 内建 /dev/tcp, 零依赖
    if timeout 3 bash -c "echo > /dev/tcp/$host/$port" 2>/dev/null; then
        opened=1
    elif command -v nc >/dev/null 2>&1; then
        nc -z -w 3 "$host" "$port" 2>/dev/null && opened=1
    elif command -v curl >/dev/null 2>&1; then
        curl -s --max-time 3 --connect-timeout 3 "telnet://$host:$port" </dev/null >/dev/null 2>&1 && opened=1
    fi
    if [ "$opened" = 1 ]; then
        ok "远程 $host:$port 可连通"
    else
        fail "远程 $host:$port 不可达"
    fi
}

if [ -z "$CHECK_LOCAL" ] && [ -z "$CHECK_REMOTE" ]; then
    list_listeners
    exit 0
fi

if [ -n "$CHECK_LOCAL" ]; then
    IFS=',' 
    for p in $CHECK_LOCAL; do
        [ -n "$p" ] && check_local_port "$p"
    done
    unset IFS
fi

if [ -n "$CHECK_REMOTE" ]; then
    IFS=','
    for t in $CHECK_REMOTE; do
        host="${t%%:*}"; port="${t##*:}"
        [ -n "$host" ] && [ -n "$port" ] && [ "$host" != "$port" ] && check_remote_port "$host" "$port"
    done
    unset IFS
fi
