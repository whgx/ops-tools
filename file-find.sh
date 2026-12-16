#!/usr/bin/env bash
#
# file-find.sh - 大文件 / 最近改动文件扫描（只读，不动任何文件）
# 用法:
#   file-find.sh /data --top 20            目录下最大的 20 个文件
#   file-find.sh /data --size 100M         找出 >100MB 的文件
#   file-find.sh /data --mtime 1           最近 1 天内改动的文件
#   file-find.sh --help                    帮助
#
set -u

TARGET=""
TOP=20
SIZE=""
MTIME=""

print_help() {
    cat <<'EOF'
file-find.sh - 大文件 / 最近改动文件扫描（只读报告, 不修改任何文件）
用法:
  file-find.sh <目录> --top 20         最大的 N 个文件（默认 20）
  file-find.sh <目录> --size 100M      大于指定大小的文件（K/M/G）
  file-find.sh <目录> --mtime 1        最近 N 天内改动的文件
  file-find.sh --help                  帮助
说明: 本脚本只生成报告, 不会移动/删除任何文件。
EOF
    exit 0
}

while [ $# -gt 0 ]; do
    case "$1" in
        --top)   TOP="${2:-20}"; shift ;;
        --size)  SIZE="${2:-}" ; shift ;;
        --mtime) MTIME="${2:-}" ; shift ;;
        -h|--help) print_help ;;
        -*) echo "未知参数: $1 (见 --help)" >&2; exit 2 ;;
        *) TARGET="$1" ;;
    esac
    shift
done

[ -n "$TARGET" ] || { echo "缺少目标目录 (见 --help)" >&2; exit 2; }
[ -d "$TARGET" ] || { echo "目录不存在: $TARGET" >&2; exit 2; }
case "$(cd "$TARGET" && pwd)" in
    /|/proc|/sys|/dev) echo "拒绝扫描系统虚拟目录: $TARGET" >&2; exit 1 ;;
esac

# 人类可读字节数
human() {
    awk -v b="$1" 'BEGIN{
        if (b>=1073741824) printf "%.2fG", b/1073741824
        else if (b>=1048576) printf "%.1fM", b/1048576
        else if (b>=1024) printf "%.1fK", b/1024
        else printf "%dB", b
    }'
}

# stat 兼容: GNU 用 -c '%s %n', BSD 用 -f '%z %N' (探测一次, 全局复用)
STAT_FMT=""
if stat -c '%s %n' "$TARGET" >/dev/null 2>&1; then
    STAT_FMT="-c"          # GNU
elif stat -f '%z %N' "$TARGET" >/dev/null 2>&1; then
    STAT_FMT="-f"          # BSD
fi
stat_size_name() {
    if [ "$STAT_FMT" = "-c" ]; then stat -c '%s %n' "$@" 2>/dev/null
    elif [ "$STAT_FMT" = "-f" ]; then stat -f '%z %N' "$@" 2>/dev/null
    else ls -dn "$@" 2>/dev/null | awk '{print $5, $NF}'   # 最终降级: ls
    fi
}
stat_size_time_name() {
    if [ "$STAT_FMT" = "-c" ]; then stat -c '%Y %s %n' "$@" 2>/dev/null
    elif [ "$STAT_FMT" = "-f" ]; then stat -f '%m %z %N' "$@" 2>/dev/null
    else ls -dn --time-style=+%s "$@" 2>/dev/null | awk '{print $6, $5, $NF}'
    fi
}

echo "== 扫描目标: $TARGET =="

# --- 按大小 ---
if [ -n "$SIZE" ]; then
    case "$SIZE" in
        *[!KMGkmg0-9]*) echo "--size 格式须为 数字[K|M|G], 如 100M" >&2; exit 2 ;;
    esac
    num=${SIZE%[KMGkmg]}
    unit=${SIZE:${#num}:1}
    unit=$(echo "$unit" | tr 'kmg' 'KMG')
    case "$unit" in
        K) bytes=$((num*1024)) ;;
        M) bytes=$((num*1048576)) ;;
        G) bytes=$((num*1073741824)) ;;
        *) bytes=$num ;;
    esac
    echo
    echo "-- 大于 $SIZE 的文件 --"
    find "$TARGET" -type f -size "+${bytes}c" -print0 2>/dev/null | \
    while IFS= read -r -d "" f; do stat_size_name "$f"; done | sort -rn | head -50 | \
    while read -r sz path; do
        printf '%10s  %s\n' "$(human "$sz")" "$path"
    done
fi

# --- 按时间 ---
if [ -n "$MTIME" ]; then
    case "$MTIME" in
        ''|*[!0-9]*) echo "--mtime 须为非负整数(天)" >&2; exit 2 ;;
    esac
    echo
    echo "-- 最近 $MTIME 天内改动的文件 (最多 50 条) --"
    find "$TARGET" -type f -mtime "-$MTIME" -print0 2>/dev/null | \
    while IFS= read -r -d "" f; do stat_size_time_name "$f"; done | sort -rn | head -50 | \
    while read -r ts sz path; do
        printf '%s  %10s  %s\n' "$(date -r "$ts" '+%F %T' 2>/dev/null || date -d "@$ts" '+%F %T' 2>/dev/null || echo "$ts")" "$(human "$sz")" "$path"
    done
fi

# --- 默认/含 --top: Top N 大文件 ---
echo
echo "-- Top $TOP 最大文件 --"
find "$TARGET" -type f -print0 2>/dev/null | \
while IFS= read -r -d "" f; do stat_size_name "$f"; done | sort -rn | head -"$TOP" | \
while read -r sz path; do
    printf '%10s  %s\n' "$(human "$sz")" "$path"
done

echo
echo "说明: 只读扫描, 未修改任何文件"
