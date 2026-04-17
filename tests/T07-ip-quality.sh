#!/usr/bin/env bash
############################################################################
# tests/T07-ip-quality.sh - IP 质量检测 + 流媒体解锁测试
############################################################################

header "🔍 T07: IP 质量 & 流媒体解锁检测"

{

local MY_IP=$(curl -s --max-time 5 ip.sb 2>/dev/null)
echo -e "${CYAN}━━━ IP 基本信息 ━━━${NC}"
echo "  IP: $MY_IP"

#--- 1. IP 质量/风险 检测 ---#
echo -e "\n${CYAN}━━━ IP 风险/质量评估 ━━━${NC}"

# ipinfo.io
local ipinfo=$(curl -s --max-time 10 "https://ipinfo.io/${MY_IP}/json" 2>/dev/null)
if [[ -n "$ipinfo" ]] && command -v jq &>/dev/null; then
    echo "  来源: ipinfo.io"
    echo "  国家: $(echo "$ipinfo" | jq -r '.country')"
    echo "  城市: $(echo "$ipinfo" | jq -r '.city')"
    echo "  ISP:  $(echo "$ipinfo" | jq -r '.org')"
    echo "  类型: $(echo "$ipinfo" | jq -r '.hostname // "N/A"')"
fi

# ip-api.com
local ipapi=$(curl -s --max-time 10 "http://ip-api.com/json/${MY_IP}?fields=status,message,country,city,isp,org,as,mobile,proxy,hosting" 2>/dev/null)
if [[ -n "$ipapi" ]] && command -v jq &>/dev/null; then
    echo ""
    echo "  来源: ip-api.com"
    echo "  ISP:      $(echo "$ipapi" | jq -r '.isp')"
    echo "  AS:       $(echo "$ipapi" | jq -r '.as')"
    echo "  代理IP:   $(echo "$ipapi" | jq -r '.proxy' | sed 's/true/⚠️ 是/;s/false/✅ 否/')"
    echo "  VPN/托管: $(echo "$ipapi" | jq -r '.hosting' | sed 's/true/⚠️ 是 (数据中心IP)/;s/false/✅ 否 (住宅IP)/')"
    echo "  移动网络: $(echo "$ipapi" | jq -r '.mobile' | sed 's/true/是/;s/false/否/')"
fi

# scamalytics 风控
echo -e "\n  ${WHITE}[Scamalytics 风控评分]${NC}"
local scam_result=$(curl -s --max-time 10 "https://scamalytics.com/ip/$MY_IP" 2>/dev/null)
if [[ -n "$scam_result" ]]; then
    local fraud_score=$(echo "$scam_result" | grep -oP 'Fraud Score: \K\d+' | head -1)
    if [[ -n "$fraud_score" ]]; then
        local sc_color="$GREEN"
        [[ $fraud_score -gt 30 ]] && sc_color="$YELLOW"
        [[ $fraud_score -gt 60 ]] && sc_color="$RED"
        echo -e "  欺诈评分: ${sc_color}${fraud_score}/100${NC}"
    else
        echo "  无法获取评分"
    fi
fi

#--- 2. IP 黑名单检测 ---#
echo -e "\n${CYAN}━━━ IP 黑名单检查 ━━━${NC}"

check_blacklist() {
    local ip="$1" dnsbl="$2" name="$3"
    local reversed=$(echo "$ip" | awk -F'.' '{print $4"."$3"."$2"."$1}')
    local result=$(dig +short +time=3 +tries=1 "${reversed}.${dnsbl}" 2>/dev/null)
    if [[ -n "$result" ]]; then
        printf "  %-30s ${RED}⚠️ 已列入${NC}\n" "$name"
    else
        printf "  %-30s ${GREEN}✅ 清洁${NC}\n" "$name"
    fi
}

check_blacklist "$MY_IP" "zen.spamhaus.org" "Spamhaus"
check_blacklist "$MY_IP" "bl.spamcop.net" "SpamCop"
check_blacklist "$MY_IP" "b.barracudacentral.org" "Barracuda"
check_blacklist "$MY_IP" "dnsbl-1.uceprotect.net" "UCEPROTECT-1"
check_blacklist "$MY_IP" "dnsbl.sorbs.net" "SORBS"
check_blacklist "$MY_IP" "cbl.abuseat.org" "CBL"

#--- 3. 流媒体解锁检测 ---#
echo -e "\n${CYAN}━━━ 流媒体解锁检测 ━━━${NC}"

# Netflix
echo -ne "  Netflix:         "
local nf_result=$(curl -sI --max-time 10 "https://www.netflix.com/title/81280792" \
    -H "User-Agent: Mozilla/5.0" 2>/dev/null)
local nf_code=$(echo "$nf_result" | grep "HTTP/" | awk '{print $2}')
local nf_region=$(echo "$nf_result" | grep -i "location" | grep -oP 'netflix\.com/\K[a-z]{2}' | head -1)
case "$nf_code" in
    200|301|302)
        if [[ -n "$nf_region" ]]; then
            echo -e "${GREEN}✅ 已解锁 (地区: ${nf_region})${NC}"
        else
            echo -e "${GREEN}✅ 已解锁${NC}"
        fi ;;
    403) echo -e "${RED}❌ 未解锁${NC}" ;;
    *)   echo -e "${YELLOW}⚠️ 检测失败 (HTTP $nf_code)${NC}" ;;
esac

# YouTube Premium
echo -ne "  YouTube Premium: "
local yt_result=$(curl -s --max-time 10 "https://www.youtube.com/premium" \
    -H "User-Agent: Mozilla/5.0" -H "Accept-Language: en-US" 2>/dev/null)
local yt_region=$(echo "$yt_result" | grep -oP '"GL":"[A-Z]{2}"' | head -1 | cut -d'"' -f4)
if [[ -n "$yt_region" ]]; then
    echo -e "${GREEN}✅ 可用 (地区: $yt_region)${NC}"
else
    echo -e "${YELLOW}⚠️ 无法确定${NC}"
fi

# Disney+
echo -ne "  Disney+:         "
local disney_result=$(curl -s --max-time 10 "https://disney.api.edge.bamgrid.com/devices" \
    -H "User-Agent: Mozilla/5.0" -H "content-type: application/json" 2>/dev/null)
if echo "$disney_result" | grep -q "forbidden\|blocked" 2>/dev/null; then
    echo -e "${RED}❌ 未解锁${NC}"
else
    echo -e "${GREEN}✅ 可能已解锁${NC}"
fi

# ChatGPT
echo -ne "  ChatGPT:         "
local gpt_result=$(curl -s --max-time 10 "https://chat.openai.com/" \
    -H "User-Agent: Mozilla/5.0" -o /dev/null -w "%{http_code}" 2>/dev/null)
case "$gpt_result" in
    200|302) echo -e "${GREEN}✅ 可用${NC}" ;;
    403)     echo -e "${RED}❌ 被阻止${NC}" ;;
    *)       echo -e "${YELLOW}⚠️ 状态: $gpt_result${NC}" ;;
esac

# TikTok
echo -ne "  TikTok:          "
local tt_region=$(curl -s --max-time 10 "https://www.tiktok.com/" \
    -H "User-Agent: Mozilla/5.0" 2>/dev/null | grep -oP '"region":"[A-Z]{2}"' | head -1 | cut -d'"' -f4)
if [[ -n "$tt_region" ]]; then
    echo -e "${GREEN}✅ 可用 (地区: $tt_region)${NC}"
else
    echo -e "${YELLOW}⚠️ 无法确定${NC}"
fi

# Spotify
echo -ne "  Spotify:         "
local sp_result=$(curl -s --max-time 10 -o /dev/null -w "%{http_code}" \
    "https://spclient.wg.spotify.com/signup/public/v1/account" 2>/dev/null)
[[ "$sp_result" == "200" || "$sp_result" == "401" ]] && \
    echo -e "${GREEN}✅ 可用${NC}" || echo -e "${YELLOW}⚠️ 状态: $sp_result${NC}"

#--- 4. 调用专业流媒体检测脚本 ---#
echo -e "\n${CYAN}━━━ 调用 RegionRestrictionCheck (全面检测) ━━━${NC}"
echo -e "  ${DIM}(耗时较长，可按 Ctrl+C 跳过)${NC}"
echo -e "  ${DIM}手动执行: bash <(curl -L -s media.ispvps.com)${NC}"

# 简化版调用
timeout 120 bash <(curl -sL "https://raw.githubusercontent.com/lmc999/RegionRestrictionCheck/main/check.sh") 2>/dev/null || \
    info "流媒体全面检测跳过 (可手动执行上述命令)"

} 2>&1 | tee -a "$LOG_FILE" "$REPORT_FILE"

log "✅ T07 IP质量/流媒体检测完成"
