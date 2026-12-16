#!/usr/bin/env bash
#
# backup.sh - 目录打包备份（tar.gz + 保留策略轮转）
# 用法:
#   backup.sh /data/app /backup --keep 7       备份 /data/app 到 /backup, 保留 7 份
#   backup.sh /data/app --keep 7               备份到同级 <目录名>-backups/
#   backup.sh --help                           帮助
#
set -u

SRC=""
DEST=""
KEEP=7

print_help() {
    cat <<'EOF'
backup.sh - 目录打包备份（tar.gz + 保留策略自动轮转）
用法:
  backup.sh <源目录> [备份目录] --keep 7
说明:
  - 备份目录缺省为 <源目录>-backups/
  - 备份文件名: <源目录名>-YYYYmmdd-HHMMSS.tar.gz
  - --keep N    最多保留 N 份, 超出自动删除最旧（按文件名排序）, 默认 7
  - 源目录最后一个 / 会被去掉; 排除常见临时目录（node_modules/.git/cache）
  - 只有当前份备份成功后才清理旧份, 失败不影响既有备份
示例:
  backup.sh /etc/nginx /backup --keep 10
  backup.sh /var/www/myapp --keep 7
EOF
    exit 0
}

while [ $# -gt 0 ]; do
    case "$1" in
        --keep) KEEP="${2:-7}"; shift ;;
        -h|--help) print_help ;;
        -*) echo "未知参数: $1 (见 --help)" >&2; exit 2 ;;
        *)
            if [ -z "$SRC" ]; then SRC="$1"; else DEST="$1"; fi
            ;;
    esac
    shift
done

[ -n "$SRC" ] || { echo "缺少源目录 (见 --help)" >&2; exit 2; }
SRC=${SRC%/}
[ -d "$SRC" ] || { echo "源目录不存在: $SRC" >&2; exit 2; }
case "$KEEP" in
    ''|*[!0-9]*) echo "--keep 须为非负整数" >&2; exit 2 ;;
esac

SRC_NAME=$(basename "$SRC")
[ -n "$DEST" ] || DEST="$(dirname "$SRC")/${SRC_NAME}-backups"
mkdir -p "$DEST" || { echo "无法创建备份目录: $DEST" >&2; exit 1; }

STAMP=$(date '+%Y%m%d-%H%M%S')
ARCHIVE="$DEST/${SRC_NAME}-${STAMP}.tar.gz"

echo "源目录:   $SRC"
echo "备份到:   $ARCHIVE"

# 排除目录存在性探测（不存在的 --exclude 在某些 tar 版本会告警）
EXCLUDES=()
for d in node_modules .git cache .cache __pycache__; do
    [ -e "$SRC/$d" ] && EXCLUDES+=("--exclude=$d")
done

if tar -czf "$ARCHIVE" "${EXCLUDES[@]+"${EXCLUDES[@]}"}" -C "$(dirname "$SRC")" "$SRC_NAME" 2>/tmp/.backup_err.$$; then
    sz=$(stat -c %s "$ARCHIVE" 2>/dev/null || stat -f %z "$ARCHIVE" 2>/dev/null || echo 0)
    awk -v b="$sz" 'BEGIN{printf "备份完成: %.1f MB\n", b/1024/1024}'
else
    echo "备份失败:" >&2
    cat /tmp/.backup_err.$$ >&2
    rm -f /tmp/.backup_err.$$ "$ARCHIVE"
    exit 1
fi
rm -f /tmp/.backup_err.$$

# 保留策略: 仅在本次成功后轮转
if [ "$KEEP" -gt 0 ]; then
    ls -1t "$DEST"/${SRC_NAME}-*.tar.gz 2>/dev/null | tail -n +$((KEEP + 1)) | while IFS= read -r old; do
        rm -f "$old" && echo "轮转删除旧备份: $old"
    done
    count=$(ls -1 "$DEST"/${SRC_NAME}-*.tar.gz 2>/dev/null | wc -l | tr -d ' ')
    echo "当前保留: $count 份 (上限 $KEEP)"
fi
