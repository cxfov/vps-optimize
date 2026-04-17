#!/usr/bin/env bash
############################################################################
# tests/T06-network-route.sh - 路由追踪 + 延迟测试 + 回程测试
############################################################################

header "🗺️ T06: 路由追踪 & 网络延迟测试"

{

#--- 1. Ping 延迟测试(国际+国内关键节点) ---#
echo -e "${CYAN}━━━ Ping 延迟测试 ━━━${NC}"

declare -A ping_targets
ping_targets=(
    ["Google DNS"]="8.8.8.8"
    ["Cloudflare"]="1.1.1.1"
    ["AWS Tokyo"]="13.112.0.1"
    ["AWS Singapore"]="13.228.0.1"
    ["AWS Frankfurt"]="3.120.0.1"
    ["AWS Virginia"]="3.80.0.1"
    ["电信DNS"]="223.5.5.5"
    ["腾讯DNS"]="119.29.29.29"
    ["百度"]="180.101.50.188"
    ["上海电信"]="101.95.120.109"
    ["广州移动"]="120.196.165.24"
    ["北京联通"]="202.106.0.20"
)

printf "  %-20s %-16s %-12s %-12s %-12s\n" "节点" "IP" "最小" "平均" "丢包"
echo "  $(printf '%.0s-' {1..75})"

for name in "Google DNS" "Cloudflare" "AWS Tokyo" "AWS Singapore" "AWS Frankfurt" \
            "AWS Virginia" "电信DNS" "腾讯DNS" "百度" "上海电信" "广州移动" "北京联通"; do
    local ip="${ping_targets[$name]}"
    local result=$(ping -c 5 -W 3 -q "$ip" 2>/dev/null)
    local stats=$(echo "$result" | grep "rtt\|round-trip" | awk -F'/' '{print $4, $5}')
    local loss=$(echo "$result" | grep "packet loss" | grep -oP '\d+%')
    local min=$(echo "$stats" | awk '{print $1}')
    local avg=$(echo "$stats" | awk '{print $2}')

    if [[ -n "$avg" ]]; then
        # 颜色编码延迟
        local color="$GREEN"
        (( $(echo "$avg > 100" | bc -l 2>/dev/null || echo 0) )) && color="$YELLOW"
        (( $(echo "$avg > 200" | bc -l 2>/dev/null || echo 0) )) && color="$RED"
        printf "  %-20s %-16s ${color}%-12s %-12s${NC} %-12s\n" \
            "$name" "$ip" "${min}ms" "${avg}ms" "${loss}"
    else
        printf "  %-20s %-16s ${RED}%-12s${NC}\n" "$name" "$ip" "超时"
    fi
done

#--- 2. MTR 路由追踪 ---#
echo -e "\n${CYAN}━━━ MTR 路由追踪 (关键节点) ━━━${NC}"

declare -A trace_targets
trace_targets=(
    ["上海电信"]="101.95.120.109"
    ["北京联通"]="202.106.0.20"
    ["广州移动"]="120.196.165.24"
    ["东京NTT"]="210.171.226.40"
    ["洛杉矶"]="198.32.176.187"
)

if command -v mtr &>/dev/null; then
    for name in "上海电信" "北京联通" "广州移动" "东京NTT" "洛杉矶"; do
        local ip="${trace_targets[$name]}"
        echo -e "\n  ${WHITE}[$name - $ip]${NC}"
        mtr -r -c 5 -n --no-dns -w "$ip" 2>/dev/null | tail -n +2
    done
else
    warn "mtr 未安装, 使用 traceroute"
    for name in "上海电信" "北京联通" "广州移动"; do
        local ip="${trace_targets[$name]}"
        echo -e "\n  ${WHITE}[$name - $ip]${NC}"
        traceroute -n -m 20 -w 3 "$ip" 2>/dev/null | tail -15
    done
fi

#--- 3. 回程路由测试 (nexttrace/besttrace) ---#
echo -e "\n${CYAN}━━━ 回程路由测试 (NextTrace) ━━━${NC}"

# 安装 nexttrace
if [[ ! -f "$TOOL_DIR/nexttrace" ]]; then
    log "下载 NextTrace..."
    local arch=$(uname -m)
    local nt_arch="amd64"
    [[ "$arch" == "aarch64" ]] && nt_arch="arm64"
    curl -sL "https://github.com/nxtrace/NTrace-core/releases/latest/download/nexttrace_linux_${nt_arch}" \
        -o "$TOOL_DIR/nexttrace" 2>/dev/null
    chmod +x "$TOOL_DIR/nexttrace" 2>/dev/null
fi

if [[ -x "$TOOL_DIR/nexttrace" ]]; then
    for name in "上海电信" "北京联通" "广州移动"; do
        local ip="${trace_targets[$name]}"
        echo -e "\n  ${WHITE}[回程 → $name - $ip]${NC}"
        timeout 30 "$TOOL_DIR/nexttrace" -M "$ip" 2>/dev/null || echo "  追踪超时"
    done
else
    warn "NextTrace 下载失败"
    info "可手动执行: curl nxtrace.org/nt | bash && nexttrace 101.95.120.109"
fi

#--- 4. 回程路由汇总 (AutoTrace / BackTrace) ---#
echo -e "\n${CYAN}━━━ 回程线路总览 ━━━${NC}"
echo -e "  ${DIM}(可按 Ctrl+C 跳过，或手动执行: curl https://raw.githubusercontent.com/zhucaidan/mtr_trace/main/mtr_trace.sh | bash)${NC}"

# 简单的回程判断
detect_route() {
    local ip="$1"
    local result=$(timeout 15 traceroute -n -m 15 -w 2 "$ip" 2>/dev/null)
    if echo "$result" | grep -q "59\.43\." ; then
        echo "CN2 (AS4809)"
    elif echo "$result" | grep -q "202\.97\." ; then
        echo "163骨干网 (AS4134)"
    elif echo "$result" | grep -q "218\.105\.\|219\.158\." ; then
        echo "联通 (AS4837)"
    elif echo "$result" | grep -q "223\.120\.\|221\.183\." ; then
        echo "移动CMI (AS58453)"
    elif echo "$result" | grep -q "9929" ; then
        echo "联通CUII (AS9929)"
    else
        echo "其他/未识别"
    fi
}

echo ""
printf "  %-16s %-20s\n" "目标" "检测线路"
echo "  $(printf '%.0s-' {1..40})"
printf "  %-16s %-20s\n" "上海电信" "$(detect_route 101.95.120.109)"
printf "  %-16s %-20s\n" "北京联通" "$(detect_route 202.106.0.20)"
printf "  %-16s %-20s\n" "广州移动" "$(detect_route 120.196.165.24)"

} 2>&1 | tee -a "$LOG_FILE" "$REPORT_FILE"

log "✅ T06 路由追踪完成"
