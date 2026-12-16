#!/usr/bin/env bash
#
# sysinfo.sh - Linux 系统信息采集脚本（优化版）
# 用法:
#   ./sysinfo.sh                人读报告（终端着色，管道输出自动去色）
#   ./sysinfo.sh --json         机器可读 JSON 输出
#   ./sysinfo.sh --no-color     强制禁用颜色
#   ./sysinfo.sh --public-ip    额外查询公网 IP（需联网，最多等 3 秒）
#   ./sysinfo.sh --help         帮助
#
# 兼容: Debian/Ubuntu/CentOS/Rocky/Alpine 等；bash 3.2+；命令缺失自动降级
# 设计借鉴: neofetch(内存精确计算/多级回退)、server_audit(CPU采样/阈值告警)
#
set -u

# ==================== 参数解析 ====================
USE_JSON=0
USE_COLOR="auto"     # auto | on | off
WANT_PUBLIC_IP=0

print_help() {
    cat <<'EOF'
sysinfo.sh - Linux 系统信息采集脚本
用法:
  bash <(curl -fsSL https://raw.githubusercontent.com/whgx/ops-tools/main/sysinfo.sh)
  ./sysinfo.sh                人读报告（终端着色，管道输出自动去色）
  ./sysinfo.sh --json         机器可读 JSON 输出
  ./sysinfo.sh --no-color     强制禁用颜色
  ./sysinfo.sh --public-ip    额外查询公网 IP（需联网，最多等 3 秒）
  ./sysinfo.sh --help         帮助

兼容: Debian/Ubuntu/CentOS/Rocky/Alpine 等；bash 3.2+；命令缺失自动降级
EOF
    exit 0
}

while [ $# -gt 0 ]; do
    case "$1" in
        -j|--json)       USE_JSON=1 ;;
        -n|--no-color)   USE_COLOR="off" ;;
        -c|--color)      USE_COLOR="on" ;;
        -p|--public-ip)  WANT_PUBLIC_IP=1 ;;
        -h|--help)       print_help ;;
        *) echo "未知参数: $1 (见 --help)" >&2; exit 2 ;;
    esac
    shift
done

# ==================== 颜色（仅 tty 且未被禁用时启用） ====================
if [ "$USE_COLOR" = "on" ] || { [ "$USE_COLOR" = "auto" ] && [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; }; then
    RED=$'\033[31m'; YEL=$'\033[33m'; GRN=$'\033[32m'
    BOLD=$'\033[1m'; DIM=$'\033[2m'; RST=$'\033[0m'
else
    RED=""; YEL=""; GRN=""; BOLD=""; DIM=""; RST=""
fi

# 阈值着色: <60 绿, <80 黄, >=80 红 (借鉴 server_audit 分级告警)
pct_color() {
    local p=${1%\%}
    case "$p" in
        ''|*[!0-9]*) printf '%s' "$1"; return ;;
    esac
    if   [ "$p" -ge 80 ]; then printf '%s%s%s' "$RED"   "$1" "$RST"
    elif [ "$p" -ge 60 ]; then printf '%s%s%s' "$YEL"   "$1" "$RST"
    else                       printf '%s%s%s' "$GRN"   "$1" "$RST"
    fi
}

line()    { printf '%s\n' "----------------------------------------"; }
section() { printf '\n%s[%s]%s\n' "$BOLD" "$1" "$RST"; }
na()      { printf '%s\n' "N/A"; }

# ==================== 采集（信息与渲染分离，借鉴 neofetch 架构） ====================

# --- 基础 ---
HOSTNAME=$(hostname 2>/dev/null || echo "")
CURRENT_USER=$(whoami 2>/dev/null || id -un 2>/dev/null || echo "")
if [ -r /proc/uptime ]; then
    UPTIME_SECONDS=$(awk '{print int($1)}' /proc/uptime)
else
    UPTIME_SECONDS=""   # macOS/BSD 降级为空
fi

# --- 操作系统 ---
if [ -r /etc/os-release ]; then
    # shellcheck disable=SC1091
    . /etc/os-release
    DISTRO=${PRETTY_NAME:-unknown}
else
    DISTRO=""
fi
KERNEL=$(uname -r 2>/dev/null || echo "")
ARCH=$(uname -m 2>/dev/null || echo "")

# --- CPU ---
# 核数: nproc 优先, 回退 /proc/cpuinfo, 再回退 sysctl(BSD)
if command -v nproc >/dev/null 2>&1; then
    CPU_CORES=$(nproc 2>/dev/null)
elif [ -r /proc/cpuinfo ]; then
    CPU_CORES=$(grep -c '^processor' /proc/cpuinfo)
elif command -v sysctl >/dev/null 2>&1; then
    CPU_CORES=$(sysctl -n hw.ncpu 2>/dev/null)
fi
CPU_CORES=${CPU_CORES:-}

# 型号: x86 取 model name; ARM(树莓派等)取 Model/Hardware; 兜底 lscpu
CPU_MODEL=""
if [ -r /proc/cpuinfo ]; then
    CPU_MODEL=$(awk -F: '/^(model name|Model|Hardware|型号)/{gsub(/^ /,"",$2); print $2; exit}' /proc/cpuinfo)
fi
[ -z "$CPU_MODEL" ] && command -v lscpu >/dev/null 2>&1 && \
    CPU_MODEL=$(lscpu 2>/dev/null | awk -F': +' '/^Model name/{print $2; exit}')

# CPU 使用率: /proc/stat 两次采样差值法 (借鉴 server_audit, 仅 Linux)
CPU_USAGE=""
if [ -r /proc/stat ] && command -v awk >/dev/null 2>&1; then
    read -r idle1 total1 <<< "$(grep '^cpu ' /proc/stat | awk '{idle=$5; sum=0; for(i=2;i<=NF;i++) sum+=$i; print idle, sum}')"
    sleep 1
    read -r idle2 total2 <<< "$(grep '^cpu ' /proc/stat | awk '{idle=$5; sum=0; for(i=2;i<=NF;i++) sum+=$i; print idle, sum}')"
    if [ -n "$total1" ] && [ -n "$total2" ] && [ "$((total2 - total1))" -gt 0 ]; then
        CPU_USAGE=$(( (100 * ((total2 - total1) - (idle2 - idle1))) / (total2 - total1) ))
    fi
fi

# 负载
LOAD_LINE=$(awk '{printf "%.2f %.2f %.2f", $1, $2, $3}' /proc/loadavg 2>/dev/null || true)
if [ -z "$LOAD_LINE" ] && command -v uptime >/dev/null 2>&1; then
    LOAD_LINE=$(uptime 2>/dev/null | sed 's/^.*load average[s]\?: *//' | tr ',' ' ' | awk '{printf "%.2f %.2f %.2f", $1, $2, $3}')
fi

# 温度: 取 thermal_zone 最大值(最热区域), 单位摄氏度
CPU_TEMP=""
for tz in /sys/class/thermal/thermal_zone*/temp; do
    [ -r "$tz" ] || continue
    t=$(cat "$tz" 2>/dev/null)
    [ -n "$t" ] && [ "$t" -gt "${CPU_TEMP:-0}" ] 2>/dev/null && CPU_TEMP=$t
done
[ -n "$CPU_TEMP" ] && CPU_TEMP=$((CPU_TEMP / 1000))
# 过滤无效值(部分 zone 恒为 0 或异常大)
if [ -n "$CPU_TEMP" ] && { [ "$CPU_TEMP" -le 0 ] || [ "$CPU_TEMP" -ge 150 ]; }; then
    CPU_TEMP=""
fi

# --- 内存 ---
# 借鉴 neofetch: 优先 MemAvailable; 老内核回退精确公式
#   used = total + shmem - free - buffers - cached - sreclaimable
MEM_TOTAL_MB=""; MEM_USED_MB=""; MEM_AVAIL_MB=""
SWAP_TOTAL_MB=0; SWAP_USED_MB=0
if [ -r /proc/meminfo ]; then
    eval "$(awk '
        /^MemTotal:/      {printf "MT=%d; ",  $2}
        /^MemAvailable:/  {printf "MA=%d; ",  $2}
        /^MemFree:/       {printf "MF=%d; ",  $2}
        /^Buffers:/       {printf "MB=%d; ",  $2}
        /^Cached:/        {printf "MC=%d; ",  $2}
        /^SReclaimable:/  {printf "MS=%d; ",  $2}
        /^Shmem:/         {printf "MH=%d; ",  $2}
        /^SwapTotal:/     {printf "ST=%d; ",  $2}
        /^SwapFree:/      {printf "SF=%d; ",  $2}
        END {print ""}
    ' /proc/meminfo)"
    [ -n "${MT:-}" ] && MEM_TOTAL_MB=$((MT / 1024))
    if [ -n "${MA:-}" ]; then
        MEM_AVAIL_MB=$((MA / 1024))
        MEM_USED_MB=$((MEM_TOTAL_MB - MEM_AVAIL_MB))
    elif [ -n "${MF:-}" ]; then
        MEM_USED_MB=$(( (MT + ${MH:-0} - MF - ${MB:-0} - ${MC:-0} - ${MS:-0}) / 1024 ))
    fi
    [ -n "${ST:-}" ] && SWAP_TOTAL_MB=$((ST / 1024))
    [ -n "${SF:-}" ] && SWAP_USED_MB=$(( (ST - SF) / 1024 ))
elif command -v free >/dev/null 2>&1; then
    # BSD/无 proc 环境
    eval "$(free -m 2>/dev/null | awk '/^Mem:/{printf "MEM_TOTAL_MB=%s; MEM_USED_MB=%s; ", $2, $3}
                                       /^Swap:/{printf "SWAP_TOTAL_MB=%s; SWAP_USED_MB=%s", $2, $3}')"
fi

# --- 磁盘 ---
# 输出 TSV: 设备\t总KB\t已用KB\t可用KB\t百分比\t挂载点
# 过滤伪文件系统; BSD df 不支持 -x, 用统一解析后过滤
DISK_TSV=""
if command -v df >/dev/null 2>&1; then
    df -Pk 2>/dev/null | awk '
        NR > 1 {
            dev=$1
            if (dev ~ /^(tmpfs|devtmpfs|devfs|squashfs|overlay|udev|autofs|map|proc|sysfs|securityfs|cgroup|efivarfs|hugetlbfs|mqueue|debugfs|tracefs|fusectl|configfs|pstore|bpf|nsfs|ramfs|fd)/) next
            if ($6 == "/System/Volumes/VM" || $6 == "/System/Volumes/Preboot" || $6 == "/System/Volumes/Update" || $6 == "/System/Volumes/xarts" || $6 == "/System/Volumes/iSCPreboot" || $6 == "/System/Volumes/Hardware" || $6 == "/System/Volumes/Update/SFR/mnt1") next
            print $1 "\t" $2 "\t" $3 "\t" $4 "\t" $5 "\t" $6
        }' > /tmp/.sysinfo_disk.$$ 2>/dev/null && DISK_TSV=/tmp/.sysinfo_disk.$$
fi

# --- 网络 ---
LOCAL_IPS=""
if command -v ip >/dev/null 2>&1; then
    LOCAL_IPS=$(ip -4 addr show scope global 2>/dev/null | awk '/inet/{gsub(/\/.*/,"",$2); print $2}' | tr '\n' ' ')
elif [ -r /proc/net/fib_trie ] && command -v awk >/dev/null 2>&1; then
    # 无 ip 命令时的降级(如 Alpine 精简镜像)
    LOCAL_IPS=$(awk '/32 host/ {getline; gsub(/ .*/,""); if ($1 !~ /^(127|0)\./) print $1}' /proc/net/fib_trie 2>/dev/null | sort -u | tr '\n' ' ')
fi
LOCAL_IPS=$(echo "$LOCAL_IPS" | xargs)

GATEWAY=""
if command -v ip >/dev/null 2>&1; then
    GATEWAY=$(ip route show default 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="via"){print $(i+1); exit}}')
elif [ -r /proc/net/route ]; then
    GATEWAY=$(awk 'NR>1 && $2=="00000000" {
        printf "%d.%d.%d.%d", strtonum("0x" substr($3,7,2)), strtonum("0x" substr($3,5,2)),
               strtonum("0x" substr($3,3,2)), strtonum("0x" substr($3,1,2)); exit}' /proc/net/route 2>/dev/null)
fi

# 公网 IP: 多级回退 dig → curl → wget, 带超时 (借鉴 neofetch)
PUBLIC_IP=""
if [ "$WANT_PUBLIC_IP" = 1 ]; then
    if command -v dig >/dev/null 2>&1; then
        PUBLIC_IP=$(dig +time=1 +tries=1 +short myip.opendns.com @resolver1.opendns.com 2>/dev/null | grep -E '^[0-9]+\.' | head -1)
    fi
    if [ -z "$PUBLIC_IP" ] && command -v curl >/dev/null 2>&1; then
        PUBLIC_IP=$(curl -s --max-time 3 https://ifconfig.me 2>/dev/null)
    fi
    if [ -z "$PUBLIC_IP" ] && command -v wget >/dev/null 2>&1; then
        PUBLIC_IP=$(wget -T 3 -qO- https://ifconfig.me 2>/dev/null)
    fi
    echo "$PUBLIC_IP" | grep -qE '^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$' || PUBLIC_IP=""
fi

# --- 进程 Top 5 ---
TOP_CPU=""; TOP_MEM=""
if command -v ps >/dev/null 2>&1; then
    # GNU ps 支持 --sort; BSD ps 不支持, 用 sort -k 降级
    if ps -eo pid,comm,%cpu --sort=-%cpu >/dev/null 2>&1; then
        TOP_CPU=$(ps -eo pid,comm,%cpu --sort=-%cpu 2>/dev/null | head -6)
        TOP_MEM=$(ps -eo pid,comm,%mem --sort=-%mem 2>/dev/null | head -6)
    else
        TOP_CPU=$(ps aux 2>/dev/null | awk 'NR>1{printf "%s %s %s%%\n", $2, $11, $3}' | sort -t'%' -k1 -rn | head -5)
        TOP_MEM=$(ps aux 2>/dev/null | awk 'NR>1{printf "%s %s %s%%\n", $2, $11, $4}' | sort -t'%' -k1 -rn | head -5)
    fi
fi

# ==================== 渲染: 人读文本 ====================
render_text() {
    fmt_uptime() {
        [ -n "$UPTIME_SECONDS" ] || { na; return; }
        local s=$UPTIME_SECONDS
        printf '%d天 %d小时 %d分钟\n' $((s/86400)) $((s%86400/3600)) $((s%3600/60))
    }

    line
    printf '%sLinux 系统信息报告%s  %s\n' "$BOLD" "$RST" "$(date '+%Y-%m-%d %H:%M:%S')"
    line

    section "主机信息"
    echo "主机名:   ${HOSTNAME:-$(na)}"
    echo "当前用户: ${CURRENT_USER:-$(na)}"
    printf  '运行时间: '; fmt_uptime

    section "操作系统"
    echo "发行版:   ${DISTRO:-$(na)}"
    echo "内核:     ${KERNEL:-$(na)}"
    echo "架构:     ${ARCH:-$(na)}"

    section "CPU"
    echo "逻辑核数: ${CPU_CORES:-$(na)}"
    echo "型号:     ${CPU_MODEL:-$(na)}"
    if [ -n "$CPU_USAGE" ]; then
        printf '使用率:   %s\n' "$(pct_color "${CPU_USAGE}%")"
    else
        echo "使用率:   $(na)"
    fi
    if [ -n "$LOAD_LINE" ]; then
        set -- $LOAD_LINE
        if [ -n "${CPU_CORES:-}" ] && [ "$CPU_CORES" -gt 0 ] 2>/dev/null; then
            local per_core
            per_core=$(awk -v l="$1" -v c="$CPU_CORES" 'BEGIN{printf "%.2f", l/c}')
            printf '负载 1m:  %s  (核均 %.2f)\n' "$1" "$per_core"
        else
            printf '负载 1m:  %s\n' "$1"
        fi
    else
        echo "负载:     $(na)"
    fi
    [ -n "$CPU_TEMP" ] && printf '温度:     %s°C\n' "$(pct_color "${CPU_TEMP}")"

    section "内存"
    if [ -n "$MEM_TOTAL_MB" ] && [ -n "$MEM_USED_MB" ]; then
        local pct
        pct=$((100 * MEM_USED_MB / MEM_TOTAL_MB))
        printf '物理内存: %d MB / %d MB  (%s)\n' "$MEM_USED_MB" "$MEM_TOTAL_MB" "$(pct_color "${pct}%")"
    else
        echo "物理内存: $(na)"
    fi
    if [ "${SWAP_TOTAL_MB:-0}" -gt 0 ] 2>/dev/null; then
        printf 'Swap:     %d MB / %d MB\n' "$SWAP_USED_MB" "$SWAP_TOTAL_MB"
    fi

    section "磁盘使用"
    if [ -n "$DISK_TSV" ] && [ -s "$DISK_TSV" ]; then
        while IFS=$'\t' read -r dev total used avail pct mount; do
            local human_total human_used
            human_total=$(awk -v k="$total" 'BEGIN{printf "%.1fG", k/1024/1024}')
            human_used=$(awk -v k="$used" 'BEGIN{printf "%.1fG", k/1024/1024}')
            printf '%-28s %8s / %-8s %s\n' "${mount}" "$human_used / $human_total" "" "$(pct_color "$pct")"
        done < "$DISK_TSV"
    else
        na
    fi

    section "网络"
    echo "本机 IP:  ${LOCAL_IPS:-$(na)}"
    echo "默认网关: ${GATEWAY:-$(na)}"
    if [ "$WANT_PUBLIC_IP" = 1 ]; then
        echo "公网 IP:  ${PUBLIC_IP:-$(na)}"
    fi

    section "CPU 占用 Top 5 进程"
    [ -n "$TOP_CPU" ] && echo "$TOP_CPU" || na

    section "内存占用 Top 5 进程"
    [ -n "$TOP_MEM" ] && echo "$TOP_MEM" || na

    line
    echo "报告结束"
    line
}

# ==================== 渲染: JSON ====================
json_escape() {
    local s=$1
    s=${s//\\/\\\\}; s=${s//\"/\\\"}
    s=${s//$'\n'/ }; s=${s//$'\r'/}
    printf '%s' "$s"
}

render_json() {
    # 磁盘 JSON 数组
    local disks=""
    if [ -n "$DISK_TSV" ] && [ -s "$DISK_TSV" ]; then
        while IFS=$'\t' read -r dev total used avail pct mount; do
            [ -n "$disks" ] && disks="$disks,"
            disks+="{\"mount\":\"$(json_escape "$mount")\",\"total_kb\":${total:-0},\"used_kb\":${used:-0},\"used_percent\":${pct%%\%}}"
        done < "$DISK_TSV"
    fi

    # Top 进程 JSON 数组
    proc_json() {
        local out="" first=1 pid comm val
        while IFS=$'\t' read -r pid comm val; do
            [ -n "$pid" ] || continue
            [ "$first" = 1 ] && first=0 || out="$out,"
            comm=${comm##*/}
            val=${val%\%}
            case "$val" in ''|*[!0-9]*) val=0 ;; esac
            out+="{\"pid\":$pid,\"comm\":\"$(json_escape "$comm")\",\"value\":$val}"
        done
        printf '%s' "[$out]"
    }
    local top_cpu_json top_mem_json
    top_cpu_json=$(echo "$TOP_CPU" | tail -n +2 | awk 'NF>=3{print $1"\t"$2"\t"$3}' | proc_json)
    top_mem_json=$(echo "$TOP_MEM" | tail -n +2 | awk 'NF>=3{print $1"\t"$2"\t"$3}' | proc_json)

    local mem_pct=0
    [ -n "$MEM_TOTAL_MB" ] && [ "$MEM_TOTAL_MB" -gt 0 ] && mem_pct=$((100 * MEM_USED_MB / MEM_TOTAL_MB))

    local up_json
    if [ -n "$UPTIME_SECONDS" ]; then up_json="$UPTIME_SECONDS"; else up_json=null; fi

    local ip_json pub_json temp_json
    ip_json="["
    local first=1 i
    for i in $LOCAL_IPS; do
        [ $first = 1 ] && first=0 || ip_json="$ip_json,"
        ip_json+="\"$(json_escape "$i")\""
    done
    ip_json+="]"

    if [ "$WANT_PUBLIC_IP" = 1 ] && [ -n "$PUBLIC_IP" ]; then pub_json="\"$PUBLIC_IP\""; else pub_json=null; fi
    if [ -n "$CPU_TEMP" ]; then temp_json="$CPU_TEMP"; else temp_json=null; fi

    local usage_json core_json
    if [ -n "$CPU_USAGE" ]; then usage_json="$CPU_USAGE"; else usage_json=null; fi
    if [ -n "$CPU_CORES" ]; then core_json="$CPU_CORES"; else core_json=null; fi

    cat <<EOF
{
  "hostname": "$(json_escape "$HOSTNAME")",
  "user": "$(json_escape "$CURRENT_USER")",
  "uptime_seconds": $up_json,
  "os": {"distro": "$(json_escape "$DISTRO")", "kernel": "$(json_escape "$KERNEL")", "arch": "$(json_escape "$ARCH")"},
  "cpu": {"model": "$(json_escape "$CPU_MODEL")", "cores": $core_json, "usage_percent": $usage_json, "load_1m": ${LOAD_LINE%% *}, "temp_celsius": $temp_json},
  "memory": {"total_mb": ${MEM_TOTAL_MB:-null}, "used_mb": ${MEM_USED_MB:-null}, "used_percent": $mem_pct, "swap_total_mb": ${SWAP_TOTAL_MB:-0}, "swap_used_mb": ${SWAP_USED_MB:-0}},
  "disk": [$disks],
  "network": {"local_ips": $ip_json, "gateway": "$(json_escape "$GATEWAY")", "public_ip": $pub_json},
  "top_cpu_processes": $top_cpu_json,
  "top_mem_processes": $top_mem_json
}
EOF
}

# ==================== 主流程 ====================
if [ "$USE_JSON" = 1 ]; then
    render_json
else
    render_text
fi

# 清理临时文件
[ -n "$DISK_TSV" ] && [ -f "$DISK_TSV" ] && rm -f "$DISK_TSV"
exit 0
