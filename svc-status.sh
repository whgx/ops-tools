#!/usr/bin/env bash
#
# svc-status.sh - systemd / OpenRC / sysvinit 服务状态一览
# 用法:
#   svc-status.sh              列出全部服务及状态（失败服务标红）
#   svc-status.sh -f           只显示失败/异常服务
#   svc-status.sh nginx        查看单个服务详情
#   svc-status.sh --help       帮助
#
set -u

USE_COLOR="auto"
FILTER="all"
SINGLE=""

print_help() {
    cat <<'EOF'
svc-status.sh - 服务状态一览（自动识别 systemd / OpenRC / sysvinit）
用法:
  svc-status.sh            全部服务状态
  svc-status.sh -f         只看失败/异常服务
  svc-status.sh <服务名>   单个服务详情
  svc-status.sh -n         禁用颜色
  svc-status.sh --help     帮助
EOF
    exit 0
}

while [ $# -gt 0 ]; do
    case "$1" in
        -f) FILTER="failed" ;;
        -n) USE_COLOR="off" ;;
        -h|--help) print_help ;;
        -*) echo "未知参数: $1 (见 --help)" >&2; exit 2 ;;
        *) SINGLE="$1" ;;
    esac
    shift
done

if [ "$USE_COLOR" = "auto" ] && [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then
    RED=$'\033[31m'; GRN=$'\033[32m'; YEL=$'\033[33m'; BOLD=$'\033[1m'; RST=$'\033[0m'
else
    RED=""; GRN=""; YEL=""; BOLD=""; RST=""
fi

# ---------- systemd ----------
if command -v systemctl >/dev/null 2>&1 && [ -d /run/systemd/system ]; then
    if [ -n "$SINGLE" ]; then
        systemctl status "$SINGLE" --no-pager -l 2>&1
        exit 0
    fi
    printf '%s\n' "$BOLD[服务状态 - systemd]$RST"
    if [ "$FILTER" = "failed" ]; then
        failed=$(systemctl list-units --type=service --state=failed --no-legend --no-pager 2>/dev/null)
        if [ -n "$failed" ]; then
            printf '%s%s%s\n' "$RED" "$failed" "$RST"
        else
            printf '%s无失败服务%s\n' "$GRN" "$RST"
        fi
    else
        systemctl list-units --type=service --all --no-legend --no-pager 2>/dev/null | \
        awk '{
            st=$4; name=$1
            color=""
            if (st ~ /failed/) printf "%s", "'"$RED"'"
            else if (st ~ /active/) printf "%s", "'"$GRN"'"
            else printf "%s", ""
            printf "%s%-8s %s%s\n", color, st, name, "'"$RST"'"
        }'
    fi
    echo
    printf '%s\n' "$BOLD[自启动但未运行]$RST"
    dead_enabled=$(systemctl list-unit-files --type=service --state=enabled --no-legend 2>/dev/null | \
        awk '{print $1}' | while read -r s; do
            systemctl is-active "$s" >/dev/null 2>&1 || echo "$s"
        done | head -20)
    if [ -n "$dead_enabled" ]; then
        printf '%s%s%s\n' "$YEL" "$dead_enabled" "$RST"
    else
        echo "无"
    fi
    exit 0
fi

# ---------- OpenRC ----------
if command -v rc-service >/dev/null 2>&1; then
    printf '%s\n' "$BOLD[服务状态 - OpenRC]$RST"
    if [ -n "$SINGLE" ]; then
        rc-service "$SINGLE" status 2>&1
        exit 0
    fi
    rc-status all 2>/dev/null | grep -E '^\s*\[|started|stopped|crashed' || rc-status 2>/dev/null
    if [ "$FILTER" = "failed" ]; then
        echo
        rc-status --crashed 2>/dev/null || true
    fi
    exit 0
fi

# ---------- sysvinit ----------
if command -v service >/dev/null 2>&1; then
    printf '%s\n' "$BOLD[服务状态 - sysvinit]$RST"
    if [ -n "$SINGLE" ]; then
        service "$SINGLE" status 2>&1
        exit 0
    fi
    for init in /etc/init.d/*; do
        [ -x "$init" ] || continue
        name=${init##*/}
        st=$(service "$name" status >/dev/null 2>&1 && echo running || echo stopped)
        case "$st" in
            running) [ "$FILTER" = "failed" ] && continue; printf '%s%-8s %s%s\n' "$GRN" "$st" "$name" "$RST" ;;
            stopped) [ "$FILTER" = "failed" ] && continue; printf '%s%-8s %s%s\n' "$YEL" "$st" "$name" "$RST" ;;
        esac
    done
    exit 0
fi

echo "未找到 systemd / OpenRC / service, 无法查询服务状态" >&2
exit 1
