#!/usr/bin/env bash
#
# disk-usage.sh - 磁盘占用分析（目录级聚合 + Top N + 条形图）
# 用法:
#   disk-usage.sh                       当前目录各子目录占用排序
#   disk-usage.sh /data                 指定目录分析
#   disk-usage.sh /data -d 2            展开两级子目录
#   disk-usage.sh /data -t 100M         只显示大于 100MB 的条目
#   disk-usage.sh --df                  各挂载点整体使用一览
#   disk-usage.sh --help                帮助
#
set -u

USE_COLOR="auto"
TARGET="."
DEPTH=1
THRESHOLD_BYTES=0
SHOW_DF=0

print_help() {
    cat <<'EOF'
disk-usage.sh - 磁盘占用分析（目录级聚合, 找出吃空间的大文件夹）
用法:
  disk-usage.sh [目录] [选项]
选项:
  -d N        展开到第 N 层子目录（默认 1, 即只看一级子目录）
  -t SIZE     只显示大于该大小的条目（K/M/G, 如 -t 100M）
  --df        各挂载点整体使用一览后退出
  -n          禁用颜色
  --help      帮助
示例:
  disk-usage.sh                     # 当前目录
  disk-usage.sh /var -d 2 -t 50M    # /var 两层深度, 只看 >50M
  disk-usage.sh --df                # 磁盘整体使用
说明: 只读扫描; 深层大目录可能较慢, Ctrl-C 可中断。
EOF
    exit 0
}

while [ $# -gt 0 ]; do
    case "$1" in
        -d) DEPTH="${2:-1}"; shift ;;
        -t) THRESHOLD_RAW="${2:-}"; shift ;;
        --df) SHOW_DF=1 ;;
        -n) USE_COLOR="off" ;;
        -h|--help) print_help ;;
        -*) echo "未知参数: $1 (见 --help)" >&2; exit 2 ;;
        *) TARGET="$1" ;;
    esac
    shift
done

if [ "$USE_COLOR" = "auto" ] && [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then
    RED=$'\033[31m'; YEL=$'\033[33m'; GRN=$'\033[32m'; BOLD=$'\033[1m'; DIM=$'\033[2m'; RST=$'\033[0m'
else
    RED=""; YEL=""; GRN=""; BOLD=""; DIM=""; RST=""
fi

case "$DEPTH" in ''|*[!0-9]*) echo "-d 须为正整数" >&2; exit 2 ;; esac
[ "$DEPTH" -ge 1 ] || { echo "-d 须 >= 1" >&2; exit 2; }
[ -d "$TARGET" ] || { echo "目录不存在: $TARGET" >&2; exit 2; }
case "$(cd "$TARGET" && pwd)" in
    /proc|/sys|/dev) echo "拒绝扫描系统虚拟目录: $TARGET" >&2; exit 1 ;;
esac

# -t 阈值换算为字节
if [ -n "${THRESHOLD_RAW:-}" ]; then
    case "$THRESHOLD_RAW" in
        *[!KMGkmg0-9]*) echo "-t 格式须为 数字[K|M|G], 如 -t 100M" >&2; exit 2 ;;
    esac
    num=${THRESHOLD_RAW%[KMGkmg]}
    unit=${THRESHOLD_RAW:${#num}:1}
    unit=$(echo "$unit" | tr 'kmg' 'KMG')
    case "$unit" in
        K) THRESHOLD_BYTES=$((num*1024)) ;;
        M) THRESHOLD_BYTES=$((num*1048576)) ;;
        G) THRESHOLD_BYTES=$((num*1073741824)) ;;
        *) THRESHOLD_BYTES=$num ;;
    esac
fi

# 人类可读
human() {
    awk -v b="$1" 'BEGIN{
        if (b>=1073741824) printf "%.2fG", b/1073741824
        else if (b>=1048576) printf "%.1fM", b/1048576
        else if (b>=1024) printf "%.1fK", b/1024
        else printf "%dB", b
    }'
}

# ---------- --df: 挂载点一览 ----------
if [ "$SHOW_DF" = 1 ]; then
    printf '%s\n' "$BOLD[磁盘挂载点使用一览]$RST"
    df -Pk 2>/dev/null | awk '
        NR > 1 {
            dev=$1
            if (dev ~ /^(tmpfs|devtmpfs|devfs|squashfs|overlay|udev|autofs|map|proc|sysfs|securityfs|cgroup|efivarfs|hugetlbfs|mqueue|debugfs|tracefs|fusectl|configfs|pstore|bpf|nsfs|ramfs|fd)/) next
            printf "%s\t%s\t%s\t%s\t%s\t%s\n", $6, $2, $3, $4, $5, dev
        }' | sort -k1 | \
    while IFS=$'\t' read -r mount total used avail pct dev; do
        p=${pct%\%}
        bar=""
        filled=$((p / 5))
        [ "$filled" -gt 20 ] && filled=20
        i=0
        while [ $i -lt $filled ]; do bar="${bar}#"; i=$((i+1)); done
        i=$filled
        while [ $i -lt 20 ]; do bar="${bar}-"; i=$((i+1)); done
        if [ "$p" -ge 90 ]; then c=$RED
        elif [ "$p" -ge 80 ]; then c=$YEL
        else c=$GRN
        fi
        printf '%-30s %s [%s] %7s / %7s\n' "$mount" "${c}${bar}${RST}" "$pct" "$(human $((used*1024)))" "$(human $((total*1024)))"
    done
    exit 0
fi

# ---------- 目录聚合 ----------
TARGET_ABS=$(cd "$TARGET" && pwd)
echo "== 分析: $TARGET_ABS  (深度 $DEPTH)$([ "$THRESHOLD_BYTES" -gt 0 ] && echo "  过滤: >$(human "$THRESHOLD_BYTES")") =="
echo "$DIM(大目录扫描可能较慢, Ctrl-C 中断)$RST"
echo

# du 聚合到指定深度; POSIX 兼容: 先整体 du -k 再按路径深度过滤
RESULT=$(du -k -d "$DEPTH" "$TARGET_ABS" 2>/dev/null | sort -rn)
if [ -z "$RESULT" ]; then
    # BSD du 不支持 -d, 降级用 depth 组合
    RESULT=$(du -k --max-depth="$DEPTH" "$TARGET_ABS" 2>/dev/null | sort -rn) || RESULT=$(du -k "$TARGET_ABS" 2>/dev/null)
fi
[ -n "$RESULT" ] || { echo "du 扫描失败或目录为空" >&2; exit 1; }

# 总大小 = 第一行（目标自身）
TOTAL_KB=$(printf '%s\n' "$RESULT" | head -1 | awk '{print $1}')

# 计算路径深度并过滤
printf '%s\n' "$RESULT" | awk -v base="$TARGET_ABS" -v depth="$DEPTH" -v thr="$THRESHOLD_BYTES" '
{
    kb=$1
    path=substr($0, index($0, "\t")+1)
    # 相对深度: 路径中 / 的个数差
    rel = gsub(/\//, "/", path) - gsub(/\//, "/", base)
    if (rel <= depth && kb*1024 >= thr) print kb "\t" path
}' | \
while IFS=$'\t' read -r kb path; do
    short=${path#"$TARGET_ABS"}
    [ -z "$short" ] && short="(本目录)"
    pct=$((kb * 100 / (TOTAL_KB > 0 ? TOTAL_KB : 1)))
    bar=""
    filled=$((pct / 5))
    i=0
    while [ $i -lt $filled ]; do bar="${bar}#"; i=$((i+1)); done
    i=$filled
    while [ $i -lt 20 ]; do bar="${bar}-"; i=$((i+1)); done
    if [ "$pct" -ge 80 ]; then c=$RED
    elif [ "$pct" -ge 50 ]; then c=$YEL
    else c=$GRN
    fi
    printf '%9s %s [%3d%%] %s%s%s\n' "$(human $((kb*1024)))" "${c}${bar}${RST}" "$pct" "$DIM" "$short" "$RST"
done

echo
printf '%s合计: %s%s\n' "$BOLD" "$(human $((TOTAL_KB*1024)))" "$RST"
