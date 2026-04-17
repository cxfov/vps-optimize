#!/usr/bin/env bash
############################################################################
# tests/T01-system-info.sh - 硬件系统信息深度检测 (修正版)
# 修复: $()子shell内引号转义错误
############################################################################

header "🔍 T01: 服务器硬件 & 系统信息总览"

{
echo -e "${CYAN}━━━━━━━━━━ 基本信息 ━━━━━━━━━━${NC}"
echo "  主机名:       $(hostname)"
echo "  系统:         $(grep PRETTY_NAME /etc/os-release | cut -d'"' -f2)"
echo "  内核:         $(uname -r)"
echo "  架构:         $(uname -m)"
echo "  虚拟化:       $(systemd-detect-virt 2>/dev/null || echo '未知')"
echo "  已运行:       $(uptime -p)"
echo "  启动时间:     $(who -b 2>/dev/null | awk '{print $3,$4}' || echo 'N/A')"
echo "  时区:         $(timedatectl show --property=Timezone --value 2>/dev/null || cat /etc/timezone 2>/dev/null || echo 'N/A')"
echo "  系统时间:     $(date '+%Y-%m-%d %H:%M:%S %Z')"

echo -e "\n${CYAN}━━━━━━━━━━ CPU 信息 ━━━━━━━━━━${NC}"
local cpu_model cpu_cores cpu_sockets cpu_threads cpu_freq cpu_cache
cpu_model=$(grep 'model name' /proc/cpuinfo | head -1 | cut -d':' -f2 | xargs)
cpu_cores=$(nproc)
cpu_sockets=$(grep 'physical id' /proc/cpuinfo 2>/dev/null | sort -u | wc -l)
[[ "$cpu_sockets" -eq 0 ]] && cpu_sockets=1
cpu_threads=$(grep -c processor /proc/cpuinfo)
cpu_freq=$(grep 'cpu MHz' /proc/cpuinfo | head -1 | cut -d':' -f2 | xargs)
cpu_cache=$(grep 'cache size' /proc/cpuinfo | head -1 | cut -d':' -f2 | xargs)

# 正确的特性检测 — 不在$()内转义引号
local has_aes has_avx has_vmx
has_aes=$(grep -o -m1 'aes' /proc/cpuinfo || true)
has_avx=$(grep -o -m1 'avx2\|avx512' /proc/cpuinfo || true)
has_vmx=$(grep -c -m1 -E 'vmx|svm' /proc/cpuinfo || true)

echo "  型号:         ${cpu_model:-N/A}"
echo "  插槽数:       $cpu_sockets"
echo "  核心数:       $cpu_cores"
echo "  线程数:       $cpu_threads"
echo "  频率:         ${cpu_freq:-N/A} MHz"
echo "  缓存:         ${cpu_cache:-N/A}"
if [[ -n "$has_aes" ]]; then
    echo "  AES-NI:       ✅ 支持"
else
    echo "  AES-NI:       ❌ 不支持"
fi
if [[ -n "$has_avx" ]]; then
    echo "  AVX:          ✅ ${has_avx}"
else
    echo "  AVX:          ❌ 不支持"
fi
if [[ "$has_vmx" -gt 0 ]]; then
    echo "  VM-x/AMD-V:   ✅ 支持"
else
    echo "  VM-x/AMD-V:   ❌ 不支持"
fi

echo -e "\n${CYAN}━━━━━━━━━━ 内存信息 ━━━━━━━━━━${NC}"
local mem_total mem_used mem_avail swap_total swap_used mem_speed
mem_total=$(free -h | awk '/Mem:/{print $2}')
mem_used=$(free -h | awk '/Mem:/{print $3}')
mem_avail=$(free -h | awk '/Mem:/{print $7}')
swap_total=$(free -h | awk '/Swap:/{print $2}')
swap_used=$(free -h | awk '/Swap:/{print $3}')
mem_speed=$(dmidecode -t memory 2>/dev/null | grep "Speed:" | grep -v Unknown | head -1 | awk '{print $2, $3}')

echo "  总计:         $mem_total"
echo "  已用:         $mem_used"
echo "  可用:         $mem_avail"
echo "  Swap 总计:    $swap_total"
echo "  Swap 已用:    $swap_used"
echo "  内存频率:     ${mem_speed:-N/A}"

echo -e "\n${CYAN}━━━━━━━━━━ 磁盘信息 ━━━━━━━━━━${NC}"
echo "  --- 块设备列表 ---"
lsblk -d -o NAME,SIZE,TYPE,ROTA,MODEL,TRAN 2>/dev/null | head -10
echo ""
echo "  --- 磁盘使用 ---"
df -hT | grep -vE 'tmpfs|devtmpfs|overlay|shm'
echo ""
echo "  --- 磁盘类型检测 ---"
local dev rota sched
for dev in $(lsblk -d -n -o NAME | grep -E '^(sd|vd|nvme|xvd)'); do
    rota=$(cat /sys/block/"$dev"/queue/rotational 2>/dev/null)
    sched=$(cat /sys/block/"$dev"/queue/scheduler 2>/dev/null)
    if [[ "$rota" == "0" ]]; then
        echo "  /dev/$dev: SSD/NVMe | 调度器: $sched"
    else
        echo "  /dev/$dev: HDD      | 调度器: $sched"
    fi
done

echo -e "\n${CYAN}━━━━━━━━━━ 网络信息 ━━━━━━━━━━${NC}"
echo "  --- IP 地址 ---"
local ipv4 ipv6
ipv4=$(curl -s --max-time 5 -4 ip.sb 2>/dev/null || curl -s --max-time 5 -4 ifconfig.me 2>/dev/null || echo 'N/A')
ipv6=$(curl -s --max-time 5 -6 ip.sb 2>/dev/null || echo 'N/A')
echo "  IPv4:         $ipv4"
echo "  IPv6:         $ipv6"

echo "  --- IP 归属 ---"
local ip_info
ip_info=$(curl -s --max-time 5 "https://ipinfo.io/${ipv4}/json" 2>/dev/null)
if [[ -n "$ip_info" ]] && command -v jq &>/dev/null; then
    echo "  国家:         $(echo "$ip_info" | jq -r '.country // "N/A"')"
    echo "  城市:         $(echo "$ip_info" | jq -r '.city // "N/A"')"
    echo "  ISP:          $(echo "$ip_info" | jq -r '.org // "N/A"')"
    echo "  ASN:          $(echo "$ip_info" | jq -r '.org // "N/A"' | awk '{print $1}')"
fi

echo ""
echo "  --- 网络接口 ---"
ip -br addr show | grep -v "^lo"

echo ""
echo "  --- DNS 服务器 ---"
grep "nameserver" /etc/resolv.conf 2>/dev/null | head -5

echo -e "\n${CYAN}━━━━━━━━━━ 系统负载 ━━━━━━━━━━${NC}"
echo "  负载:         $(cat /proc/loadavg)"
echo "  进程数:       $(ps aux | wc -l)"
echo "  TCP连接:      $(ss -t 2>/dev/null | wc -l)"
echo "  已用FD:       $(cat /proc/sys/fs/file-nr | awk '{print $1 "/" $3}')"
echo "  熵池:         $(cat /proc/sys/kernel/random/entropy_avail 2>/dev/null || echo 'N/A')"

} 2>&1 | tee -a "$LOG_FILE" "$REPORT_FILE"

log "✅ T01 系统信息检测完成"
