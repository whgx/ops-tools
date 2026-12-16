#!/usr/bin/env bash
#
# log-clean.sh - 日志清理（默认 dry-run, 走废纸篓不直接删）
# 用法:
#   log-clean.sh /var/log --days 30              预览 30 天前的 .log 文件（默认只预览）
#   log-clean.sh /var/log --days 30 --apply      确认后移入 ~/.Trash
#   log-clean.sh --help                          帮助
#
# 安全设计: 默认 dry-run 只预览不动作; --apply 才移入废纸篓; 拒绝清理 / 等根目录
#
set -u

TARGET=""
DAYS=30
APPLY=0

print_help() {
    cat <<'EOF'
log-clean.sh - 日志清理（默认 dry-run, 移入废纸篓而非直接删除）
用法:
  log-clean.sh <目录> --days 30          预览 30 天前修改过的 .log / *.log.* 文件
  log-clean.sh <目录> --days 30 --apply  实际执行: 移入系统废纸篓
选项:
  --days N      按修改时间过滤, 默认 30 天
  --apply       真正执行（默认只预览）
  --help        帮助
安全设计:
  - 默认 dry-run, 只列出将清理的文件和总大小
  - 拒绝操作 /、/etc、/usr、/bin、/boot、$HOME 等危险路径
  - 删除走废纸篓(trash/gio trash), 无废纸篓工具时须二次输入 yes 确认才用 rm
EOF
    exit 0
}

while [ $# -gt 0 ]; do
    case "$1" in
        --days) DAYS="${2:-30}"; shift ;;
        --apply) APPLY=1 ;;
        -h|--help) print_help ;;
        -*) echo "未知参数: $1 (见 --help)" >&2; exit 2 ;;
        *) TARGET="$1" ;;
    esac
    shift
done

[ -n "$TARGET" ] || { echo "缺少目标目录 (见 --help)" >&2; exit 2; }
[ -d "$TARGET" ] || { echo "目录不存在: $TARGET" >&2; exit 2; }

# 危险路径黑名单
case "$(cd "$TARGET" && pwd)" in
    /|/etc|/usr|/bin|/sbin|/boot|/dev|/proc|/sys|"$HOME")
        echo "拒绝操作危险路径: $TARGET" >&2; exit 1 ;;
esac

case "$DAYS" in
    ''|*[!0-9]*) echo "--days 须为非负整数" >&2; exit 2 ;;
esac

if [ "$APPLY" != 1 ]; then
    echo "== DRY-RUN 预览模式 (加 --apply 才会实际清理) =="
fi
echo "目标: $TARGET  条件: 修改时间 > $DAYS 天 的日志文件"
echo

# 收集文件清单: *.log 与 *.log.* (轮转归档)
FILE_LIST=$(mktemp)
find "$TARGET" -type f \( -name "*.log" -o -name "*.log.*" \) -mtime "+$DAYS" > "$FILE_LIST" 2>/dev/null

TOTAL=0; COUNT=0
while IFS= read -r f; do
    [ -f "$f" ] || continue
    sz=$(stat -c %s "$f" 2>/dev/null || stat -f %z "$f" 2>/dev/null || echo 0)
    TOTAL=$((TOTAL + sz)); COUNT=$((COUNT + 1))
    printf '%10d  %s\n' "$sz" "$f"
done < "$FILE_LIST"

echo
if [ "$COUNT" -eq 0 ]; then
    echo "没有符合条件的日志文件, 无需清理"
    rm -f "$FILE_LIST"
    exit 0
fi

awk -v t="$TOTAL" 'BEGIN{printf "共 %d 个文件, 合计 %.1f MB\n", '"$COUNT"', t/1024/1024}'

if [ "$APPLY" != 1 ]; then
    rm -f "$FILE_LIST"
    echo "预览结束, 未做任何改动。确认无误后加 --apply 执行。"
    exit 0
fi

# ---- 实际清理: 优先废纸篓 ----
moved=0; failed=0
if command -v trash >/dev/null 2>&1; then
    TRASH_CMD="trash"
elif command -v gio >/dev/null 2>&1; then
    TRASH_CMD="gio trash"
fi

if [ -n "${TRASH_CMD:-}" ]; then
    while IFS= read -r f; do
        if $TRASH_CMD "$f" 2>/dev/null; then moved=$((moved+1)); else failed=$((failed+1)); echo "失败: $f"; fi
    done < "$FILE_LIST"
    echo "已移入废纸篓: $moved 个, 失败: $failed 个"
else
    printf '未找到 trash/gio 工具。将使用 rm 直接删除, 输入 yes 确认: '
    read -r answer
    [ "$answer" = "yes" ] || { echo "已取消"; rm -f "$FILE_LIST"; exit 1; }
    while IFS= read -r f; do
        if rm -f "$f" 2>/dev/null; then moved=$((moved+1)); else failed=$((failed+1)); echo "失败: $f"; fi
    done < "$FILE_LIST"
    echo "已删除: $moved 个, 失败: $failed 个"
fi

rm -f "$FILE_LIST"
