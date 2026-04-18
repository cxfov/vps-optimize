#!/usr/bin/env bash
############################################################################
# tests/T07-ip-quality.sh - IP质量 + 流媒体/AI服务解锁检测 v3.3
# 重写: 更新全部检测接口, 增加AI服务, 替换过时工具
############################################################################

header "🔍 T07: IP 质量 & 解锁检测"

# 辅助函数
_out() { echo -e "$*" | tee -a "$LOG_FILE" "$REPORT_FILE"; }

# 统一 User-Agent
UA="Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/125.0.0.0 Safari/537.36"

# 获取公网 IP
MY_IPV4=$(curl -s --max-time 5 -4 ip.sb 2>/dev/null || \
          curl -s --max-time 5 -4 ifconfig.me 2>/dev/null || \
          curl -s --max-time 5 -4 api.ipify.org 2>/dev/null || echo "")
MY_IPV6=$(curl -s --max-time 5 -6 ip.sb 2>/dev/null || echo "")

_out "${CYAN}━━━━━━━━━━ IP 基本信息 ━━━━━━━━━━${NC}"
_out "  IPv4: ${MY_IPV4:-获取失败}"
_out "  IPv6: ${MY_IPV6:-无/获取失败}"

if [[ -z "$MY_IPV4" ]]; then
    error "无法获取公网IP, 跳过检测"
    return 0 2>/dev/null || true
fi

#===========================================================================
# 1. IP 归属 + 质量评估
#===========================================================================
_out "\n${CYAN}━━━━━━━━━━ IP 归属 & 质量 ━━━━━━━━━━${NC}"

# --- ip-api.com (无需key, 可靠) ---
ipapi=$(curl -s --max-time 8 \
    "http://ip-api.com/json/${MY_IPV4}?fields=status,country,countryCode,city,isp,org,as,asname,mobile,proxy,hosting,query" \
    2>/dev/null || true)

if [[ -n "$ipapi" ]] && command -v jq &>/dev/null; then
    api_st=$(echo "$ipapi" | jq -r '.status // ""' 2>/dev/null || true)
    if [[ "$api_st" == "success" ]]; then
        ip_country=$(echo "$ipapi" | jq -r '.country // "N/A"')
        ip_cc=$(echo "$ipapi" | jq -r '.countryCode // ""')
        ip_city=$(echo "$ipapi" | jq -r '.city // "N/A"')
        ip_isp=$(echo "$ipapi" | jq -r '.isp // "N/A"')
        ip_as=$(echo "$ipapi" | jq -r '.as // "N/A"')
        ip_asname=$(echo "$ipapi" | jq -r '.asname // "N/A"')
        ip_proxy=$(echo "$ipapi" | jq -r '.proxy // false')
        ip_hosting=$(echo "$ipapi" | jq -r '.hosting // false')
        ip_mobile=$(echo "$ipapi" | jq -r '.mobile // false')

        _out "  国家:     $ip_country ($ip_cc)"
        _out "  城市:     $ip_city"
        _out "  ISP:      $ip_isp"
        _out "  AS:       $ip_as ($ip_asname)"

        [[ "$ip_proxy" == "true" ]]   && _out "  代理IP:   ${RED}⚠️ 是${NC}"   || _out "  代理IP:   ${GREEN}✅ 否${NC}"
        [[ "$ip_hosting" == "true" ]] && _out "  数据中心: ${YELLOW}⚠️ 是${NC}" || _out "  数据中心: ${GREEN}✅ 否 (住宅IP)${NC}"
        [[ "$ip_mobile" == "true" ]]  && _out "  移动网络: 是"                  || _out "  移动网络: 否"
    fi
elif [[ -n "$ipapi" ]]; then
    # jq 不可用, 纯文本解析
    _out "  $(echo "$ipapi" | grep -oP '"country":"\K[^"]+' 2>/dev/null | head -1 || echo 'N/A')"
fi

# --- ipinfo.io (补充 ASN 信息) ---
ipinfo=$(curl -s --max-time 8 "https://ipinfo.io/${MY_IPV4}/json" 2>/dev/null || true)
if [[ -n "$ipinfo" ]] && command -v jq &>/dev/null; then
    ip_org=$(echo "$ipinfo" | jq -r '.org // "N/A"' 2>/dev/null || true)
    ip_hostname=$(echo "$ipinfo" | jq -r '.hostname // "N/A"' 2>/dev/null || true)
    _out "  组织:     $ip_org"
    [[ "$ip_hostname" != "N/A" ]] && _out "  rDNS:     $ip_hostname"
fi

# --- Scamalytics 风控评分 ---
_out "\n  ${WHITE}[欺诈风控评分]${NC}"
scam_page=$(curl -s --max-time 10 -H "User-Agent: $UA" "https://scamalytics.com/ip/$MY_IPV4" 2>/dev/null || true)
if [[ -n "$scam_page" ]]; then
    fraud_score=$(echo "$scam_page" | grep -oP 'Fraud Score:\s*\K\d+' 2>/dev/null | head -1 || true)
    risk_level=$(echo "$scam_page" | grep -oP 'risk:\s*\K[a-zA-Z ]+' 2>/dev/null | head -1 || true)
    if [[ -n "$fraud_score" ]]; then
        sc_color="$GREEN"; rating="低风险"
        [[ $fraud_score -gt 25 ]] && sc_color="$YELLOW" && rating="中风险"
        [[ $fraud_score -gt 50 ]] && sc_color="$RED" && rating="高风险"
        [[ $fraud_score -gt 75 ]] && rating="极高风险"
        _out "  Scamalytics: ${sc_color}${fraud_score}/100${NC} (${rating})"
    else
        _out "  Scamalytics: 无法获取 (可能被限制)"
    fi
else
    _out "  Scamalytics: 连接失败"
fi

# --- ipregistry.co (IP类型判断) ---
ipreg=$(curl -s --max-time 8 "https://api.ipregistry.co/${MY_IPV4}?key=tryout" 2>/dev/null || true)
if [[ -n "$ipreg" ]] && command -v jq &>/dev/null; then
    ipreg_type=$(echo "$ipreg" | jq -r '.connection.type // "N/A"' 2>/dev/null || true)
    ipreg_vpn=$(echo "$ipreg" | jq -r '.security.is_vpn // false' 2>/dev/null || true)
    ipreg_tor=$(echo "$ipreg" | jq -r '.security.is_tor // false' 2>/dev/null || true)
    ipreg_relay=$(echo "$ipreg" | jq -r '.security.is_relay // false' 2>/dev/null || true)
    _out "  连接类型: $ipreg_type"
    [[ "$ipreg_vpn" == "true" ]]   && _out "  VPN:      ${YELLOW}⚠️ 检测到${NC}"
    [[ "$ipreg_tor" == "true" ]]   && _out "  Tor:      ${RED}⚠️ 检测到${NC}"
    [[ "$ipreg_relay" == "true" ]] && _out "  中继:     ${YELLOW}⚠️ 检测到${NC}"
fi

#===========================================================================
# 2. IP 黑名单检测
#===========================================================================
_out "\n${CYAN}━━━━━━━━━━ IP 黑名单检查 ━━━━━━━━━━${NC}"

check_bl() {
    local ip="$1" dnsbl="$2" name="$3"
    local reversed
    reversed=$(echo "$ip" | awk -F'.' '{print $4"."$3"."$2"."$1}')
    local result
    result=$(dig +short +time=3 +tries=1 "${reversed}.${dnsbl}" 2>/dev/null || true)
    if [[ -n "$result" ]] && [[ "$result" != *"NXDOMAIN"* ]]; then
        printf "  %-28s ${RED}⚠️ 已列入${NC}\n" "$name" | tee -a "$LOG_FILE" "$REPORT_FILE"
    else
        printf "  %-28s ${GREEN}✅ 清洁${NC}\n" "$name" | tee -a "$LOG_FILE" "$REPORT_FILE"
    fi
}

check_bl "$MY_IPV4" "zen.spamhaus.org"         "Spamhaus ZEN"
check_bl "$MY_IPV4" "bl.spamcop.net"           "SpamCop"
check_bl "$MY_IPV4" "b.barracudacentral.org"   "Barracuda"
check_bl "$MY_IPV4" "dnsbl-1.uceprotect.net"   "UCEPROTECT-1"
check_bl "$MY_IPV4" "dnsbl.sorbs.net"          "SORBS"
check_bl "$MY_IPV4" "cbl.abuseat.org"          "CBL"
check_bl "$MY_IPV4" "all.s5h.net"              "S5H"
check_bl "$MY_IPV4" "dnsbl.dronebl.org"        "DroneBL"

#===========================================================================
# 3. AI 服务 可用性检测
#===========================================================================
_out "\n${CYAN}━━━━━━━━━━ AI 服务可用性 ━━━━━━━━━━${NC}"

# --- ChatGPT / OpenAI ---
echo -ne "  ChatGPT (OpenAI):    " | tee -a "$LOG_FILE" "$REPORT_FILE"
# 使用 Cloudflare trace 检测 OpenAI 是否允许该地区
oai_trace=$(curl -s --max-time 8 "https://chat.openai.com/cdn-cgi/trace" -H "User-Agent: $UA" 2>/dev/null || true)
oai_loc=$(echo "$oai_trace" | grep -oP '^loc=\K.*' || true)
oai_code=$(curl -s --max-time 8 -o /dev/null -w "%{http_code}" \
    "https://api.openai.com/v1/models" -H "Authorization: Bearer sk-test" 2>/dev/null || echo "000")
# 401 = API可达(认证失败), 403 = 地区封锁, 200 = 不可能
if [[ "$oai_code" == "401" ]]; then
    _out "${GREEN}✅ 可用${NC} (地区: ${oai_loc:-N/A})"
elif [[ "$oai_code" == "403" ]]; then
    _out "${RED}❌ 地区限制${NC} (地区: ${oai_loc:-N/A})"
elif [[ -n "$oai_loc" ]]; then
    _out "${YELLOW}⚠️ 网页可达, API状态: ${oai_code}${NC} (地区: $oai_loc)"
else
    _out "${YELLOW}⚠️ 连接失败${NC}"
fi

# --- Claude / Anthropic ---
echo -ne "  Claude (Anthropic):  " | tee -a "$LOG_FILE" "$REPORT_FILE"
claude_code=$(curl -s --max-time 10 -o /dev/null -w "%{http_code}" \
    "https://claude.ai/login" -H "User-Agent: $UA" -L 2>/dev/null || echo "000")
claude_api=$(curl -s --max-time 8 -o /dev/null -w "%{http_code}" \
    "https://api.anthropic.com/v1/messages" \
    -H "x-api-key: sk-test" -H "anthropic-version: 2023-06-01" \
    -H "content-type: application/json" -d '{}' 2>/dev/null || echo "000")
if [[ "$claude_code" == "200" || "$claude_code" == "302" ]]; then
    _out "${GREEN}✅ 网页可用${NC} (API: ${claude_api})"
elif [[ "$claude_code" == "403" ]]; then
    _out "${RED}❌ 地区限制${NC}"
elif [[ "$claude_api" == "401" ]]; then
    _out "${GREEN}✅ API可达${NC} (网页: ${claude_code})"
else
    _out "${YELLOW}⚠️ 状态: 网页${claude_code}/API${claude_api}${NC}"
fi

# --- Google Gemini ---
echo -ne "  Gemini (Google):     " | tee -a "$LOG_FILE" "$REPORT_FILE"
gemini_code=$(curl -s --max-time 10 -o /dev/null -w "%{http_code}" \
    "https://gemini.google.com/" -H "User-Agent: $UA" -L 2>/dev/null || echo "000")
gemini_api=$(curl -s --max-time 8 -o /dev/null -w "%{http_code}" \
    "https://generativelanguage.googleapis.com/v1beta/models?key=test" 2>/dev/null || echo "000")
if [[ "$gemini_code" == "200" ]]; then
    _out "${GREEN}✅ 可用${NC}"
elif [[ "$gemini_code" == "403" || "$gemini_code" == "451" ]]; then
    _out "${RED}❌ 地区限制${NC}"
elif [[ "$gemini_api" == "400" || "$gemini_api" == "403" ]]; then
    # 400=key无效但API可达, 403=地区限制
    [[ "$gemini_api" == "400" ]] && _out "${GREEN}✅ API可达${NC}" || _out "${RED}❌ API地区限制${NC}"
else
    _out "${YELLOW}⚠️ 状态: ${gemini_code}${NC}"
fi

# --- Meta AI ---
echo -ne "  Meta AI:             " | tee -a "$LOG_FILE" "$REPORT_FILE"
meta_code=$(curl -s --max-time 10 -o /dev/null -w "%{http_code}" \
    "https://www.meta.ai/" -H "User-Agent: $UA" -L 2>/dev/null || echo "000")
case "$meta_code" in
    200)     _out "${GREEN}✅ 可用${NC}" ;;
    403|451) _out "${RED}❌ 地区限制${NC}" ;;
    *)       _out "${YELLOW}⚠️ 状态: ${meta_code}${NC}" ;;
esac

# --- Microsoft Copilot ---
echo -ne "  Microsoft Copilot:   " | tee -a "$LOG_FILE" "$REPORT_FILE"
copilot_code=$(curl -s --max-time 10 -o /dev/null -w "%{http_code}" \
    "https://copilot.microsoft.com/" -H "User-Agent: $UA" -L 2>/dev/null || echo "000")
case "$copilot_code" in
    200|302) _out "${GREEN}✅ 可用${NC}" ;;
    403|451) _out "${RED}❌ 地区限制${NC}" ;;
    *)       _out "${YELLOW}⚠️ 状态: ${copilot_code}${NC}" ;;
esac

# --- Perplexity ---
echo -ne "  Perplexity AI:       " | tee -a "$LOG_FILE" "$REPORT_FILE"
pplx_code=$(curl -s --max-time 10 -o /dev/null -w "%{http_code}" \
    "https://www.perplexity.ai/" -H "User-Agent: $UA" -L 2>/dev/null || echo "000")
case "$pplx_code" in
    200|302) _out "${GREEN}✅ 可用${NC}" ;;
    403|451) _out "${RED}❌ 限制${NC}" ;;
    *)       _out "${YELLOW}⚠️ 状态: ${pplx_code}${NC}" ;;
esac

#===========================================================================
# 4. 流媒体服务解锁检测
#===========================================================================
_out "\n${CYAN}━━━━━━━━━━ 流媒体服务 ━━━━━━━━━━${NC}"

# --- Netflix ---
echo -ne "  Netflix:             " | tee -a "$LOG_FILE" "$REPORT_FILE"
# 检测两个标题: 自制剧(全球可看) + 非自制(需解锁)
nf_self=$(curl -s --max-time 10 -o /dev/null -w "%{http_code}" \
    -L "https://www.netflix.com/title/80018499" \
    -H "User-Agent: $UA" -H "Accept-Language: en-US" 2>/dev/null || echo "000")
nf_nonself=$(curl -s --max-time 10 -o /dev/null -w "%{http_code}" \
    -L "https://www.netflix.com/title/70143836" \
    -H "User-Agent: $UA" -H "Accept-Language: en-US" 2>/dev/null || echo "000")
# Netflix 通过 API 获取地区
nf_region_resp=$(curl -s --max-time 10 \
    "https://www.netflix.com/" -H "User-Agent: $UA" -L -D - -o /dev/null 2>/dev/null || true)
nf_region=$(echo "$nf_region_resp" | grep -i "netflix.com" | grep -oP '/[a-z]{2}/' | head -1 | tr -d '/' || true)

if [[ "$nf_nonself" == "200" ]]; then
    _out "${GREEN}✅ 完整解锁${NC} (地区: ${nf_region:-N/A})"
elif [[ "$nf_self" == "200" ]]; then
    _out "${YELLOW}⚠️ 仅自制剧${NC} (地区: ${nf_region:-N/A})"
elif [[ "$nf_self" == "403" ]]; then
    _out "${RED}❌ 未解锁${NC}"
else
    _out "${YELLOW}⚠️ 检测异常 (自制:${nf_self} 非自制:${nf_nonself})${NC}"
fi

# --- YouTube Premium ---
echo -ne "  YouTube Premium:     " | tee -a "$LOG_FILE" "$REPORT_FILE"
yt_page=$(curl -s --max-time 10 "https://www.youtube.com/premium" \
    -H "User-Agent: $UA" -H "Accept-Language: en-US" -L 2>/dev/null || true)
yt_region=$(echo "$yt_page" | grep -oP '"GL"\s*:\s*"[A-Z]{2}"' 2>/dev/null | head -1 | grep -oP '[A-Z]{2}' || true)
yt_premium=$(echo "$yt_page" | grep -ci "Premium" 2>/dev/null || echo "0")
if [[ -n "$yt_region" ]] && [[ "$yt_premium" -gt 0 ]]; then
    _out "${GREEN}✅ 可用 (地区: $yt_region)${NC}"
elif [[ -n "$yt_region" ]]; then
    _out "${YELLOW}⚠️ 地区: $yt_region (Premium状态不确定)${NC}"
else
    _out "${YELLOW}⚠️ 无法确定${NC}"
fi

# --- Disney+ ---
echo -ne "  Disney+:             " | tee -a "$LOG_FILE" "$REPORT_FILE"
# Disney+ 使用 GraphQL API 检测
disney_resp=$(curl -s --max-time 10 "https://disney.api.edge.bamgrid.com/graph/v1/device/graphql" \
    -H "User-Agent: $UA" -H "content-type: application/json" \
    -H "authorization: ZGlzbmV5JmJyb3dzZXImMS4wLjA.Cu56AgSfBTDag5NiRA81oLHkDZfu5L3CKadnefEAY84" \
    -d '{"query":"mutation{activateSession(device:{platform:\"browser\",type:\"desktop\"}){account{activeProfile{name}}}}"}' \
    2>/dev/null || true)
disney_code=$(curl -s --max-time 10 -o /dev/null -w "%{http_code}" \
    "https://www.disneyplus.com/" -H "User-Agent: $UA" -L 2>/dev/null || echo "000")
if [[ "$disney_code" == "200" ]] || echo "$disney_resp" | grep -qi "account\|profile\|session" 2>/dev/null; then
    _out "${GREEN}✅ 可用${NC}"
elif echo "$disney_resp" | grep -qi "forbidden\|blocked\|unavailable\|country" 2>/dev/null; then
    _out "${RED}❌ 地区限制${NC}"
else
    _out "${YELLOW}⚠️ 状态: HTTP ${disney_code}${NC}"
fi

# --- Amazon Prime Video ---
echo -ne "  Amazon Prime Video:  " | tee -a "$LOG_FILE" "$REPORT_FILE"
prime_code=$(curl -s --max-time 10 -o /dev/null -w "%{http_code}" \
    "https://www.primevideo.com/" -H "User-Agent: $UA" -L 2>/dev/null || echo "000")
prime_region=$(curl -s --max-time 10 "https://www.primevideo.com/" \
    -H "User-Agent: $UA" -L 2>/dev/null | grep -oP '"currentTerritory"\s*:\s*"[A-Z]{2}"' 2>/dev/null | \
    grep -oP '[A-Z]{2}' | head -1 || true)
case "$prime_code" in
    200|301|302) _out "${GREEN}✅ 可用${NC} (地区: ${prime_region:-N/A})" ;;
    403|451)     _out "${RED}❌ 限制${NC}" ;;
    *)           _out "${YELLOW}⚠️ 状态: ${prime_code}${NC}" ;;
esac

# --- Spotify ---
echo -ne "  Spotify:             " | tee -a "$LOG_FILE" "$REPORT_FILE"
sp_resp=$(curl -s --max-time 10 "https://spclient.wg.spotify.com/signup/public/v1/account" \
    -H "Accept: application/json" -H "User-Agent: $UA" 2>/dev/null || true)
sp_code=$(curl -s --max-time 10 -o /dev/null -w "%{http_code}" \
    "https://spclient.wg.spotify.com/signup/public/v1/account" 2>/dev/null || echo "000")
sp_country=$(echo "$sp_resp" | grep -oP '"country"\s*:\s*"[A-Z]{2}"' 2>/dev/null | grep -oP '[A-Z]{2}' || true)
if [[ "$sp_code" == "200" || "$sp_code" == "401" || "$sp_code" == "400" ]]; then
    _out "${GREEN}✅ 可用${NC} (地区: ${sp_country:-N/A})"
elif [[ "$sp_code" == "403" ]]; then
    _out "${RED}❌ 限制${NC}"
else
    _out "${YELLOW}⚠️ 状态: ${sp_code}${NC}"
fi

# --- TikTok ---
echo -ne "  TikTok:              " | tee -a "$LOG_FILE" "$REPORT_FILE"
tt_resp=$(curl -s --max-time 10 "https://www.tiktok.com/api/v2/region/" \
    -H "User-Agent: $UA" 2>/dev/null || true)
tt_region2=$(echo "$tt_resp" | grep -oP '"region_code"\s*:\s*"[A-Z]{2}"' 2>/dev/null | grep -oP '[A-Z]{2}' | head -1 || true)
# 备选方法
if [[ -z "$tt_region2" ]]; then
    tt_page=$(curl -s --max-time 10 "https://www.tiktok.com/" -H "User-Agent: $UA" -L 2>/dev/null || true)
    tt_region2=$(echo "$tt_page" | grep -oP '"region"\s*:\s*"[A-Z]{2}"' 2>/dev/null | head -1 | grep -oP '[A-Z]{2}' || true)
fi
tt_code=$(curl -s --max-time 8 -o /dev/null -w "%{http_code}" "https://www.tiktok.com/" -H "User-Agent: $UA" -L 2>/dev/null || echo "000")
if [[ -n "$tt_region2" ]]; then
    _out "${GREEN}✅ 可用 (地区: $tt_region2)${NC}"
elif [[ "$tt_code" == "200" ]]; then
    _out "${GREEN}✅ 可用${NC}"
elif [[ "$tt_code" == "403" || "$tt_code" == "451" ]]; then
    _out "${RED}❌ 限制${NC}"
else
    _out "${YELLOW}⚠️ 状态: ${tt_code}${NC}"
fi

# --- Steam 商店 ---
echo -ne "  Steam:               " | tee -a "$LOG_FILE" "$REPORT_FILE"
steam_resp=$(curl -s --max-time 10 "https://store.steampowered.com/api/storesalesrequestfailed" \
    -H "User-Agent: $UA" 2>/dev/null || true)
steam_cc=$(curl -s --max-time 10 "https://store.steampowered.com/" -H "User-Agent: $UA" -L 2>/dev/null | \
    grep -oP '"cc"\s*:\s*"[a-z]{2}"' 2>/dev/null | grep -oP '[a-z]{2}' | head -1 || true)
steam_code=$(curl -s --max-time 8 -o /dev/null -w "%{http_code}" \
    "https://store.steampowered.com/" -H "User-Agent: $UA" -L 2>/dev/null || echo "000")
if [[ "$steam_code" == "200" ]]; then
    _out "${GREEN}✅ 可用 (货币区: ${steam_cc:-N/A})${NC}"
else
    _out "${YELLOW}⚠️ 状态: ${steam_code}${NC}"
fi

#===========================================================================
# 5. 其他常用服务
#===========================================================================
_out "\n${CYAN}━━━━━━━━━━ 其他服务 ━━━━━━━━━━${NC}"

# --- Cloudflare WARP ---
echo -ne "  Cloudflare WARP:     " | tee -a "$LOG_FILE" "$REPORT_FILE"
cf_trace=$(curl -s --max-time 5 "https://www.cloudflare.com/cdn-cgi/trace" 2>/dev/null || true)
cf_warp=$(echo "$cf_trace" | grep -oP '^warp=\K.*' || echo "off")
cf_loc=$(echo "$cf_trace" | grep -oP '^loc=\K.*' || echo "N/A")
case "$cf_warp" in
    "on"|"plus") _out "${GREEN}✅ WARP ${cf_warp}${NC} (节点: $cf_loc)" ;;
    *)           _out "  未使用WARP (节点: $cf_loc)" ;;
esac

# --- GitHub ---
echo -ne "  GitHub:              " | tee -a "$LOG_FILE" "$REPORT_FILE"
gh_code=$(curl -s --max-time 10 -o /dev/null -w "%{http_code}" \
    "https://github.com/" -H "User-Agent: $UA" -L 2>/dev/null || echo "000")
gh_api=$(curl -s --max-time 8 -o /dev/null -w "%{http_code}" \
    "https://api.github.com/" 2>/dev/null || echo "000")
if [[ "$gh_code" == "200" && "$gh_api" == "200" ]]; then
    _out "${GREEN}✅ 完全可用${NC}"
elif [[ "$gh_code" == "200" ]]; then
    _out "${GREEN}✅ 网页可用${NC} (API: $gh_api)"
else
    _out "${YELLOW}⚠️ 状态: ${gh_code}${NC}"
fi

# --- Docker Hub ---
echo -ne "  Docker Hub:          " | tee -a "$LOG_FILE" "$REPORT_FILE"
dh_code=$(curl -s --max-time 10 -o /dev/null -w "%{http_code}" \
    "https://registry-1.docker.io/v2/" 2>/dev/null || echo "000")
case "$dh_code" in
    401) _out "${GREEN}✅ 可用 (需认证)${NC}" ;;   # 正常 — 匿名401
    200) _out "${GREEN}✅ 可用${NC}" ;;
    403) _out "${RED}❌ 被限制${NC}" ;;
    *)   _out "${YELLOW}⚠️ 状态: ${dh_code}${NC}" ;;
esac

# --- Telegram ---
echo -ne "  Telegram:            " | tee -a "$LOG_FILE" "$REPORT_FILE"
tg_code=$(curl -s --max-time 10 -o /dev/null -w "%{http_code}" \
    "https://web.telegram.org/" -H "User-Agent: $UA" -L 2>/dev/null || echo "000")
case "$tg_code" in
    200|302) _out "${GREEN}✅ 可用${NC}" ;;
    403)     _out "${RED}❌ 限制${NC}" ;;
    *)       _out "${YELLOW}⚠️ 状态: ${tg_code}${NC}" ;;
esac

# --- Wikipedia (编辑权限) ---
echo -ne "  Wikipedia:           " | tee -a "$LOG_FILE" "$REPORT_FILE"
wiki_resp=$(curl -s --max-time 10 \
    "https://en.wikipedia.org/w/api.php?action=query&meta=userinfo&uiprop=blockinfo&format=json" \
    2>/dev/null || true)
if echo "$wiki_resp" | grep -q "anon" 2>/dev/null; then
    if echo "$wiki_resp" | grep -q "blockedby" 2>/dev/null; then
        _out "${RED}❌ IP被封禁 (无法编辑)${NC}"
    else
        _out "${GREEN}✅ 可正常编辑${NC}"
    fi
else
    _out "${YELLOW}⚠️ 无法确定${NC}"
fi

#===========================================================================
# 6. 全面检测工具 (替代过时的 RegionRestrictionCheck)
#===========================================================================
_out "\n${CYAN}━━━━━━━━━━ 全面解锁检测工具 ━━━━━━━━━━${NC}"
_out ""
_out "  上面已完成主要服务检测。如需更全面的测试:"
_out ""
_out "  ${WHITE}[1]${NC}  MediaUnlockTest  — Go编写, 速度快, 持续维护"
_out "  ${WHITE}[2]${NC}  check.unlock.media — Shell脚本, 兼容性好"
_out "  ${WHITE}[3]${NC}  跳过"
_out ""

read -rp "  选择 [1/2/3] (默认3): " ext_choice < /dev/tty 2>/dev/null || ext_choice="3"

case "${ext_choice:-3}" in
    1)
        _out "\n  正在下载 MediaUnlockTest..."
        local arch_tag="amd64"
        case "$(uname -m)" in
            aarch64|arm64) arch_tag="arm64" ;;
            x86_64)        arch_tag="amd64" ;;
        esac
        local mut_bin="$TOOL_DIR/media-unlock-test"

        if [[ ! -x "$mut_bin" ]]; then
            # 尝试从 GitHub 下载
            curl -sL --max-time 30 \
                "https://github.com/nkeonkeo/MediaUnlockTest/releases/latest/download/MediaUnlockTest_linux_${arch_tag}" \
                -o "$mut_bin" 2>/dev/null || true

            if [[ -s "$mut_bin" ]]; then
                chmod +x "$mut_bin"
            else
                # 备选下载源
                curl -sL --max-time 30 \
                    "https://raw.githubusercontent.com/nkeonkeo/MediaUnlockTest/main/release/MediaUnlockTest_linux_${arch_tag}" \
                    -o "$mut_bin" 2>/dev/null || true
                [[ -s "$mut_bin" ]] && chmod +x "$mut_bin"
            fi
        fi

        if [[ -x "$mut_bin" ]]; then
            _out "  运行中 (约30-60秒)..."
            timeout 120 "$mut_bin" 2>&1 | tee -a "$LOG_FILE" "$REPORT_FILE" || \
                warn "MediaUnlockTest 执行超时"
        else
            warn "下载失败, 尝试手动执行:"
            _out "  ${WHITE}bash <(curl -Ls unlock.moe)${NC}"
        fi
        ;;
    2)
        _out "\n  正在执行 check.unlock.media..."
        _out "  ${DIM}(需要选择区域, 输入对应数字回车)${NC}"

        local check_script="/tmp/unlock_check_$$.sh"
        if curl -sL --max-time 30 "https://check.unlock.media" -o "$check_script" 2>/dev/null && \
           [[ -s "$check_script" ]]; then
            timeout 180 bash "$check_script" < /dev/tty 2>&1 | tee -a "$LOG_FILE" "$REPORT_FILE" || \
                warn "检测超时或被中断"
            rm -f "$check_script"
        else
            warn "下载失败"
            _out "  手动执行: ${WHITE}bash <(curl -Ls check.unlock.media)${NC}"
            rm -f "$check_script" 2>/dev/null
        fi
        ;;
    *)
        info "已跳过全面检测"
        _out ""
        _out "  稍后可手动执行:"
        _out "  ${WHITE}bash <(curl -Ls unlock.moe)${NC}             # MediaUnlockTest"
        _out "  ${WHITE}bash <(curl -Ls check.unlock.media)${NC}     # Shell版"
        ;;
esac

log "✅ T07 IP质量/解锁检测完成"
