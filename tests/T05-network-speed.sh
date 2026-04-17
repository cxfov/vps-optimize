#!/usr/bin/env bash
############################################################################
# tests/T05-network-speed.sh - 三网测速 + 国际测速
############################################################################

header "🌐 T05: 网络带宽测速"

{

echo -e "${CYAN}━━━ 网络基本信息 ━━━${NC}"
echo "  出口 IP: $(curl -s --max-time 5 ip.sb 2>/dev/null || echo 'N/A')"
for iface in $(ip -br link show | grep UP | awk '{print $1}' | grep -v lo); do
    local speed=$(ethtool $iface 2>/dev/null | grep "Speed:" | awk '{print $2}')
    echo "  接口 $iface: 链路速率 ${speed:-未知}"
done

#--- 1. speedtest-cli 国际测速 ---#
echo -e "\n${CYAN}━━━ Speedtest.net 国际节点 ━━━${NC}"
if command -v speedtest-cli &>/dev/null; then
    speedtest-cli --simple 2>/dev/null || speedtest-cli 2>/dev/null | grep -E "Download|Upload|Ping"
elif command -v speedtest &>/dev/null; then
    speedtest --simple 2>/dev/null
else
    # 尝试安装
    pip3 install speedtest-cli 2>/dev/null && speedtest-cli --simple 2>/dev/null || \
    warn "speedtest-cli 不可用"
fi

#--- 2. 使用 iperf3 公用服务器 ---#
echo -e "\n${CYAN}━━━ iperf3 公共服务器测试 ━━━${NC}"
if command -v iperf3 &>/dev/null || apt-get install -y -qq iperf3 2>/dev/null; then
    local iperf_servers=(
        "bouygues.iperf.fr"
        "ping.online.net"
        "iperf.biznetnetworks.com"
    )
    for srv in "${iperf_servers[@]}"; do
        echo -e "\n  ${WHITE}[$srv]${NC}"
        timeout 20 iperf3 -c "$srv" -p 5200 -t 8 -P 2 2>/dev/null | \
            grep -E "sender|receiver" | tail -2 || echo "  连接超时"
    done
fi

#--- 3. 中国三网测速 (curl 下载测速) ---#
echo -e "\n${CYAN}━━━ 中国三网下载测速 ━━━${NC}"

declare -A cn_nodes
cn_nodes=(
    ["电信-上海"]="http://speedtest1.sh.chinatelecom.com.cn:8080/speedtest/upload.php"
    ["联通-上海"]="http://speedtest1.online.sh.cninfo.net:8080/speedtest/upload.php"
    ["移动-北京"]="http://speedtest.bmcc.com.cn:8080/speedtest/upload.php"
    ["电信-广州"]="http://speedtest2.gd.chinatelecom.com.cn:8080/speedtest/upload.php"
)

# 测速函数: curl 下载 10 秒
speed_test_curl() {
    local url="$1" name="$2"
    # 使用 100MB 测试文件
    local test_url="${url%/*}/random4000x4000.jpg"
    local result=$(curl -so /dev/null -w "%{speed_download}" --max-time 10 --connect-timeout 5 "$test_url" 2>/dev/null)
    if [[ -n "$result" ]] && [[ "$result" != "0.000" ]]; then
        local mbps=$(echo "scale=2; $result / 1048576 * 8" | bc 2>/dev/null)
        printf "  %-16s %8s Mbps\n" "$name:" "${mbps:-N/A}"
    else
        printf "  %-16s %8s\n" "$name:" "超时"
    fi
}

# 也可以用常见的 CDN 文件测速
echo -e "\n  ${WHITE}[大文件下载测速]${NC}"
declare -A download_tests
download_tests=(
    ["Cloudflare"]="https://speed.cloudflare.com/__down?bytes=104857600"
    ["Hetzner(DE)"]="https://speed.hetzner.de/100MB.bin"
    ["OVH(FR)"]="https://proof.ovh.net/files/100Mb.dat"
    ["Vultr-LA"]="https://lax-ca-us-ping.vultr.com/vultr.com.100MB.bin"
    ["Vultr-TYO"]="https://hnd-jp-ping.vultr.com/vultr.com.100MB.bin"
    ["Vultr-SG"]="https://sgp-ping.vultr.com/vultr.com.100MB.bin"
)

for name in "${!download_tests[@]}"; do
    local url="${download_tests[$name]}"
    local speed=$(curl -so /dev/null -w "%{speed_download}" --max-time 12 --connect-timeout 5 "$url" 2>/dev/null)
    if [[ -n "$speed" ]] && (( $(echo "$speed > 0" | bc -l 2>/dev/null || echo 0) )); then
        local mbps=$(echo "scale=2; $speed / 1048576 * 8" | bc 2>/dev/null)
        printf "  %-16s ↓ %8s Mbps\n" "$name:" "${mbps}"
    else
        printf "  %-16s ↓ %8s\n" "$name:" "超时"
    fi
done

#--- 4. Hyperspeed 三网测速(脚本) ---#
echo -e "\n${CYAN}━━━ 调用三网测速脚本 ━━━${NC}"
echo -e "  ${DIM}(需要额外时间，可按 Ctrl+C 跳过)${NC}"

if [[ ! -f "$TOOL_DIR/speed" ]]; then
    local arch=$(uname -m)
    case "$arch" in
        x86_64)  arch="amd64" ;;
        aarch64) arch="arm64" ;;
    esac
    curl -sL "https://raw.githubusercontent.com/i-abc/Speedtest/main/speed" -o "$TOOL_DIR/speed" 2>/dev/null
    chmod +x "$TOOL_DIR/speed" 2>/dev/null
fi

if [[ -x "$TOOL_DIR/speed" ]]; then
    timeout 120 "$TOOL_DIR/speed" 2>/dev/null || warn "三网测速超时/失败"
else
    info "可手动执行: bash <(curl -sL bash.icu/speedtest)"
fi

} 2>&1 | tee -a "$LOG_FILE" "$REPORT_FILE"

log "✅ T05 网络测速完成"
