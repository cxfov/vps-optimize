#!/usr/bin/env bash
############################################################################
# tests/T07-ip-quality.sh - IP 质量 + 流媒体解锁 (v3.2 修正)
# 修复:
#   1. 移除大括号+tee管道, 改为逐行tee, 保证输出实时可见
#   2. RegionRestrictionCheck 移到管道外独立执行, 保留stdin交互
#   3. 增加超时保护和跳过选项
############################################################################

header "🔍 T07: IP 质量 & 流媒体解锁检测"

# 辅助函数: 输出同时写入日志+报告
_out() {
    echo -e "$*" | tee -a "$LOG_FILE" "$REPORT_FILE"
}

MY_IP=$(curl -s --max-time 5 ip.sb 2>/dev/null || curl -s --max-time 5 ifconfig.me 2>/dev/null || echo "")

_out "${CYAN}━━━ IP 基本信息 ━━━${NC}"
_out "  IP: ${MY_IP:-获取失败}"

if [[ -z "$MY_IP" ]]; then
    error "无法获取公网IP, 跳过IP质量检测"
    log "✅ T07 跳过"
    return 0 2>/dev/null || true
fi

#===========================================================================
# 1. IP 质量/风险 检测
#===========================================================================
_out "\n${CYAN}━━━ IP 风险/质量评估 ━━━${NC}"

# ipinfo.io
ipinfo=$(curl -s --max-time 10 "https://ipinfo.io/${MY_IP}/json" 2>/dev/null || true)
if [[ -n "$ipinfo" ]] && command -v jq &>/dev/null; then
    _out "  来源: ipinfo.io"
    _out "  国家: $(echo "$ipinfo" | jq -r '.country // "N/A"')"
    _out "  城市: $(echo "$ipinfo" | jq -r '.city // "N/A"')"
    _out "  ISP:  $(echo "$ipinfo" | jq -r '.org // "N/A"')"
    _out "  类型: $(echo "$ipinfo" | jq -r '.hostname // "N/A"')"
else
    _out "  ipinfo.io: 获取失败或jq未安装"
fi

# ip-api.com
ipapi=$(curl -s --max-time 10 "http://ip-api.com/json/${MY_IP}?fields=status,country,city,isp,org,as,mobile,proxy,hosting" 2>/dev/null || true)
if [[ -n "$ipapi" ]] && command -v jq &>/dev/null; then
    api_status=$(echo "$ipapi" | jq -r '.status // ""' 2>/dev/null || true)
    if [[ "$api_status" == "success" ]]; then
        _out ""
        _out "  来源: ip-api.com"
        _out "  ISP:      $(echo "$ipapi" | jq -r '.isp // "N/A"')"
        _out "  AS:       $(echo "$ipapi" | jq -r '.as // "N/A"')"
        proxy_val=$(echo "$ipapi" | jq -r '.proxy // "N/A"')
        hosting_val=$(echo "$ipapi" | jq -r '.hosting // "N/A"')
        mobile_val=$(echo "$ipapi" | jq -r '.mobile // "N/A"')
        [[ "$proxy_val" == "true" ]] && proxy_val="⚠️ 是" || proxy_val="✅ 否"
        [[ "$hosting_val" == "true" ]] && hosting_val="⚠️ 是 (数据中心IP)" || hosting_val="✅ 否 (住宅IP)"
        [[ "$mobile_val" == "true" ]] && mobile_val="是" || mobile_val="否"
        _out "  代理IP:   $proxy_val"
        _out "  VPN/托管: $hosting_val"
        _out "  移动网络: $mobile_val"
    fi
fi

# scamalytics
_out "\n  ${WHITE}[Scamalytics 风控评分]${NC}"
scam_result=$(curl -s --max-time 10 "https://scamalytics.com/ip/$MY_IP" 2>/dev/null || true)
if [[ -n "$scam_result" ]]; then
    fraud_score=$(echo "$scam_result" | grep -oP 'Fraud Score: \K\d+' 2>/dev/null | head -1 || true)
    if [[ -n "$fraud_score" ]]; then
        sc_color="$GREEN"
        [[ $fraud_score -gt 30 ]] && sc_color="$YELLOW"
        [[ $fraud_score -gt 60 ]] && sc_color="$RED"
        _out "  欺诈评分: ${sc_color}${fraud_score}/100${NC}"
    else
        _out "  无法获取评分 (可能被限制访问)"
    fi
else
    _out "  Scamalytics 连接失败"
fi

#===========================================================================
# 2. IP 黑名单检测
#===========================================================================
_out "\n${CYAN}━━━ IP 黑名单检查 ━━━${NC}"

check_blacklist() {
    local ip="$1" dnsbl="$2" name="$3"
    local reversed
    reversed=$(echo "$ip" | awk -F'.' '{print $4"."$3"."$2"."$1}')
    local result
    result=$(dig +short +time=3 +tries=1 "${reversed}.${dnsbl}" 2>/dev/null || true)
    if [[ -n "$result" ]]; then
        _out "  $(printf '%-30s' "$name") ${RED}⚠️ 已列入${NC}"
    else
        _out "  $(printf '%-30s' "$name") ${GREEN}✅ 清洁${NC}"
    fi
}

check_blacklist "$MY_IP" "zen.spamhaus.org" "Spamhaus"
check_blacklist "$MY_IP" "bl.spamcop.net" "SpamCop"
check_blacklist "$MY_IP" "b.barracudacentral.org" "Barracuda"
check_blacklist "$MY_IP" "dnsbl-1.uceprotect.net" "UCEPROTECT-1"
check_blacklist "$MY_IP" "dnsbl.sorbs.net" "SORBS"
check_blacklist "$MY_IP" "cbl.abuseat.org" "CBL"

#===========================================================================
# 3. 内置流媒体解锁检测 (非交互, 不会卡住)
#===========================================================================
_out "\n${CYAN}━━━ 流媒体解锁检测 ━━━${NC}"

# Netflix
echo -ne "  Netflix:         " | tee -a "$LOG_FILE" "$REPORT_FILE"
nf_result=$(curl -sI --max-time 10 "https://www.netflix.com/title/81280792" \
    -H "User-Agent: Mozilla/5.0 (Windows NT 10.0; Win64; x64)" 2>/dev/null || true)
nf_code=$(echo "$nf_result" | grep -i "HTTP/" | tail -1 | awk '{print $2}')
nf_region=$(echo "$nf_result" | grep -i "location" | grep -oP 'netflix\.com/\K[a-z]{2}' 2>/dev/null | head -1 || true)
case "$nf_code" in
    200|301|302)
        if [[ -n "$nf_region" ]]; then
            _out "${GREEN}✅ 已解锁 (地区: ${nf_region})${NC}"
        else
            _out "${GREEN}✅ 已解锁${NC}"
        fi ;;
    403) _out "${RED}❌ 未解锁${NC}" ;;
    *)   _out "${YELLOW}⚠️ 检测失败 (HTTP ${nf_code:-超时})${NC}" ;;
esac

# YouTube Premium
echo -ne "  YouTube Premium: " | tee -a "$LOG_FILE" "$REPORT_FILE"
yt_result=$(curl -s --max-time 10 "https://www.youtube.com/premium" \
    -H "User-Agent: Mozilla/5.0" -H "Accept-Language: en-US" 2>/dev/null || true)
yt_region=$(echo "$yt_result" | grep -oP '"GL":"[A-Z]{2}"' 2>/dev/null | head -1 | cut -d'"' -f4 || true)
if [[ -n "$yt_region" ]]; then
    _out "${GREEN}✅ 可用 (地区: $yt_region)${NC}"
else
    _out "${YELLOW}⚠️ 无法确定${NC}"
fi

# Disney+
echo -ne "  Disney+:         " | tee -a "$LOG_FILE" "$REPORT_FILE"
disney_result=$(curl -s --max-time 10 "https://disney.api.edge.bamgrid.com/devices" \
    -H "User-Agent: Mozilla/5.0" -H "content-type: application/json" 2>/dev/null || true)
if echo "$disney_result" | grep -qi "forbidden\|blocked" 2>/dev/null; then
    _out "${RED}❌ 未解锁${NC}"
elif [[ -n "$disney_result" ]]; then
    _out "${GREEN}✅ 可能已解锁${NC}"
else
    _out "${YELLOW}⚠️ 连接失败${NC}"
fi

# ChatGPT
echo -ne "  ChatGPT:         " | tee -a "$LOG_FILE" "$REPORT_FILE"
gpt_result=$(curl -s --max-time 10 "https://chat.openai.com/" \
    -H "User-Agent: Mozilla/5.0" -o /dev/null -w "%{http_code}" 2>/dev/null || echo "000")
case "$gpt_result" in
    200|302) _out "${GREEN}✅ 可用${NC}" ;;
    403)     _out "${RED}❌ 被阻止${NC}" ;;
    *)       _out "${YELLOW}⚠️ 状态: ${gpt_result}${NC}" ;;
esac

# TikTok
echo -ne "  TikTok:          " | tee -a "$LOG_FILE" "$REPORT_FILE"
tt_region=$(curl -s --max-time 10 "https://www.tiktok.com/" \
    -H "User-Agent: Mozilla/5.0" 2>/dev/null | grep -oP '"region":"[A-Z]{2}"' 2>/dev/null | head -1 | cut -d'"' -f4 || true)
if [[ -n "$tt_region" ]]; then
    _out "${GREEN}✅ 可用 (地区: $tt_region)${NC}"
else
    _out "${YELLOW}⚠️ 无法确定${NC}"
fi

# Spotify
echo -ne "  Spotify:         " | tee -a "$LOG_FILE" "$REPORT_FILE"
sp_result=$(curl -s --max-time 10 -o /dev/null -w "%{http_code}" \
    "https://spclient.wg.spotify.com/signup/public/v1/account" 2>/dev/null || echo "000")
if [[ "$sp_result" == "200" || "$sp_result" == "401" ]]; then
    _out "${GREEN}✅ 可用${NC}"
else
    _out "${YELLOW}⚠️ 状态: ${sp_result}${NC}"
fi

#===========================================================================
# 4. 专业流媒体检测 (交互式 — 在管道外独立执行)
#===========================================================================
_out "\n${CYAN}━━━ 全面流媒体检测 (RegionRestrictionCheck) ━━━${NC}"
_out "  ${DIM}此脚本有交互选项, 需要你手动选择区域${NC}"
_out ""
_out "  ${WHITE}[1]${NC}  立即运行 RegionRestrictionCheck"
_out "  ${WHITE}[2]${NC}  跳过 (可稍后手动执行)"
_out ""

# 注意: read 必须从真实终端读取, 不能在管道内
read -rp "  选择 [1/2] (默认2): " rrc_choice < /dev/tty 2>/dev/null || rrc_choice="2"

case "${rrc_choice:-2}" in
    1)
        _out "  正在下载并执行 RegionRestrictionCheck..."
        _out "  (如果卡住太久, 按 Ctrl+C 退出, 不影响其他功能)"
        _out ""

        # 关键修正: 直接在终端执行, 不通过管道
        # 下载脚本到临时文件再执行, 而不是 bash <(curl)
        local rrc_script="/tmp/rrc_check_$$.sh"
        if curl -sL --max-time 30 \
            "https://raw.githubusercontent.com/lmc999/RegionRestrictionCheck/main/check.sh" \
            -o "$rrc_script" 2>/dev/null && [[ -s "$rrc_script" ]]; then

            # 直接执行(继承终端stdin/stdout), 用timeout限制总时间
            timeout 180 bash "$rrc_script" < /dev/tty 2>&1 | tee -a "$LOG_FILE" "$REPORT_FILE" || \
                warn "RegionRestrictionCheck 超时或出错"
            rm -f "$rrc_script"
        else
            warn "RegionRestrictionCheck 脚本下载失败"
            _out "  手动执行: bash <(curl -L -s check.unlock.media)"
            rm -f "$rrc_script"
        fi
        ;;
    *)
        info "已跳过全面流媒体检测"
        _out ""
        _out "  ${DIM}稍后可手动执行:${NC}"
        _out "  ${WHITE}bash <(curl -L -s check.unlock.media)${NC}"
        _out "  ${WHITE}bash <(curl -L -s media.ispvps.com)${NC}"
        ;;
esac

log "✅ T07 IP质量/流媒体检测完成"
