#!/usr/bin/env bash
############################################################################
# optimize.sh - Debian 12 VPS 全能测试 + 全面优化 主控脚本 v3.2
# 兼容: Debian 12 / 1Panel / Docker
# 修正: 移除set -e 改为容错模式, 错误提示但不退出
############################################################################

# 只保留 -u (提示未定义变量) 不用 -e (不自动退出)
set -uo pipefail

#========================= 全局变量 =========================#
export SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export MODULES_DIR="${SCRIPT_DIR}/modules"
export TESTS_DIR="${SCRIPT_DIR}/tests"
export CONFIG_DIR="${SCRIPT_DIR}/config"
export LOG_DIR="${SCRIPT_DIR}/logs"
export BACKUP_DIR="${SCRIPT_DIR}/backups/$(date +%Y%m%d_%H%M%S)"
export LOG_FILE="${LOG_DIR}/session_$(date +%Y%m%d_%H%M%S).log"
export REPORT_DIR="${SCRIPT_DIR}/reports"
export REPORT_FILE="${REPORT_DIR}/report_$(date +%Y%m%d_%H%M%S).txt"
export NEW_SSH_PORT="${NEW_SSH_PORT:-22}"
export TOOL_DIR="${SCRIPT_DIR}/.tools"
export SELECTED_TIMEZONE="${SELECTED_TIMEZONE:-}"

# 颜色
RED='\033[0;31m';    GREEN='\033[0;32m';  YELLOW='\033[1;33m'
BLUE='\033[0;34m';   PURPLE='\033[0;35m'; CYAN='\033[0;36m'
WHITE='\033[1;37m';  GRAY='\033[0;37m';   NC='\033[0m'
BOLD='\033[1m';      DIM='\033[2m'

# 错误计数器
MODULE_ERRORS=0

#========================= 工具函数 =========================#
log()      { echo -e "${GREEN}[$(date '+%H:%M:%S')] ✓${NC} $*" | tee -a "$LOG_FILE"; }
warn()     { echo -e "${YELLOW}[$(date '+%H:%M:%S')] ⚠${NC} $*" | tee -a "$LOG_FILE"; }
error()    { echo -e "${RED}[$(date '+%H:%M:%S')] ✗${NC} $*" | tee -a "$LOG_FILE"; ((MODULE_ERRORS++)) || true; }
info()     { echo -e "${BLUE}[$(date '+%H:%M:%S')] ℹ${NC} $*" | tee -a "$LOG_FILE"; }
divider()  { echo -e "${DIM}$(printf '%.0s─' {1..62})${NC}" | tee -a "$LOG_FILE"; }

header() {
    echo "" | tee -a "$LOG_FILE"
    echo -e "${CYAN}╔══════════════════════════════════════════════════════════════╗${NC}" | tee -a "$LOG_FILE"
    printf "${CYAN}║${NC} ${BOLD}${WHITE}%-60s${NC} ${CYAN}║${NC}\n" "$*" | tee -a "$LOG_FILE"
    echo -e "${CYAN}╚══════════════════════════════════════════════════════════════╝${NC}" | tee -a "$LOG_FILE"
    echo "" | tee -a "$LOG_FILE"
}

backup_file() {
    local filepath="$1"
    if [[ -f "$filepath" ]]; then
        local backup_path="${BACKUP_DIR}$(dirname "$filepath")"
        mkdir -p "$backup_path"
        cp -a "$filepath" "${backup_path}/$(basename "$filepath")"
    fi
}

progress_bar() {
    local current=$1 total=$2 width=40
    local pct=$(( current * 100 / total ))
    local filled=$(( current * width / total ))
    local empty=$(( width - filled ))
    printf "\r  ${CYAN}[${NC}"
    printf "%${filled}s" | tr ' ' '█'
    printf "%${empty}s" | tr ' ' '░'
    printf "${CYAN}]${NC} ${WHITE}%3d%%${NC}" "$pct"
    [[ $current -eq $total ]] && echo ""
}

check_root() {
    if [[ $EUID -ne 0 ]]; then
        echo -e "${RED}必须以 root 权限运行${NC}"
        exit 1
    fi
}

check_os() {
    if ! grep -qi "debian" /etc/os-release 2>/dev/null; then
        echo -e "${RED}仅支持 Debian 系统${NC}"
        exit 1
    fi
    local ver
    ver=$(grep VERSION_ID /etc/os-release 2>/dev/null | cut -d'"' -f2 || echo "0")
    if [[ "$ver" -lt 11 ]] 2>/dev/null; then
        warn "建议 Debian 12+，当前: $ver"
    fi
    log "系统: Debian $ver | 内核: $(uname -r)"
}

#========================= 时区识别与选择 =========================#
select_timezone() {
    header "🕐 时区配置"

    local current_tz
    current_tz=$(timedatectl show --property=Timezone --value 2>/dev/null || \
                 cat /etc/timezone 2>/dev/null || \
                 readlink -f /etc/localtime 2>/dev/null | sed 's|.*/zoneinfo/||' || \
                 echo "UTC")

    local detected_tz="" detected_country="" detected_city=""

    # 尝试通过 IP 检测所在地时区
    local geo_info
    geo_info=$(curl -s --max-time 5 "http://ip-api.com/line/?fields=status,country,city,timezone" 2>/dev/null || true)
    if [[ -n "$geo_info" ]]; then
        local status_line
        status_line=$(echo "$geo_info" | sed -n '1p')
        if [[ "$status_line" == "success" ]]; then
            detected_country=$(echo "$geo_info" | sed -n '2p')
            detected_city=$(echo "$geo_info" | sed -n '3p')
            detected_tz=$(echo "$geo_info" | sed -n '4p')
        fi
    fi

    # 用 jq 作为备选解析
    if [[ -z "$detected_tz" ]] && command -v jq &>/dev/null; then
        geo_info=$(curl -s --max-time 5 "http://ip-api.com/json/?fields=status,country,city,timezone" 2>/dev/null || true)
        if [[ -n "$geo_info" ]]; then
            local geo_status
            geo_status=$(echo "$geo_info" | jq -r '.status // ""' 2>/dev/null || true)
            if [[ "$geo_status" == "success" ]]; then
                detected_tz=$(echo "$geo_info" | jq -r '.timezone // ""' 2>/dev/null || true)
                detected_country=$(echo "$geo_info" | jq -r '.country // ""' 2>/dev/null || true)
                detected_city=$(echo "$geo_info" | jq -r '.city // ""' 2>/dev/null || true)
            fi
        fi
    fi

    if [[ -n "$detected_tz" ]] && [[ ! -f "/usr/share/zoneinfo/${detected_tz}" ]]; then
        detected_tz=""
    fi

    echo -e "  ${WHITE}当前系统时区:${NC}   ${CYAN}${current_tz}${NC}"
    echo -e "  ${WHITE}当前系统时间:${NC}   $(date '+%Y-%m-%d %H:%M:%S %Z')"
    if [[ -n "$detected_tz" ]]; then
        echo -e "  ${WHITE}服务器所在地:${NC}   ${detected_country} / ${detected_city}"
        echo -e "  ${WHITE}所在地时区:${NC}     ${CYAN}${detected_tz}${NC}"
    fi
    echo ""
    echo -e "  ${WHITE}[1]${NC}  保持当前: ${CYAN}${current_tz}${NC}"
    if [[ -n "$detected_tz" ]] && [[ "$detected_tz" != "$current_tz" ]]; then
        echo -e "  ${WHITE}[2]${NC}  所在地时区: ${CYAN}${detected_tz}${NC} (${detected_country}/${detected_city})"
    fi
    echo -e "  ${WHITE}[3]${NC}  UTC"
    echo -e "  ${WHITE}[4]${NC}  手动输入"
    echo ""

    local tz_choice final_tz="$current_tz"
    read -rp "  请选择 [1-4] (默认1): " tz_choice
    case "${tz_choice:-1}" in
        2) [[ -n "$detected_tz" ]] && final_tz="$detected_tz" ;;
        3) final_tz="UTC" ;;
        4) read -rp "  输入时区 (如 Asia/Shanghai): " final_tz
           if [[ ! -f "/usr/share/zoneinfo/${final_tz}" ]]; then
               warn "无效时区，使用当前: $current_tz"
               final_tz="$current_tz"
           fi ;;
    esac

    timedatectl set-timezone "$final_tz" 2>/dev/null || warn "timedatectl 不可用"
    export SELECTED_TIMEZONE="$final_tz"
    log "时区: $final_tz | 时间: $(date '+%Y-%m-%d %H:%M:%S %Z')"
}

install_test_deps() {
    log "安装测试工具依赖..."
    apt-get update -qq 2>/dev/null || true
    apt-get install -y -qq \
        curl wget bc jq sysbench fio \
        traceroute mtr-tiny dnsutils net-tools iproute2 \
        pciutils lshw dmidecode hdparm \
        python3 ethtool 2>/dev/null || true
    if ! command -v speedtest-cli &>/dev/null; then
        apt-get install -y -qq speedtest-cli 2>/dev/null || \
        pip3 install speedtest-cli 2>/dev/null || true
    fi
    mkdir -p "$TOOL_DIR"
}

#========================= 关键: 容错模块执行 =========================#
run_module() {
    local module="$1" dir="$2"
    local path="${dir}/${module}"
    if [[ ! -f "$path" ]]; then
        error "模块不存在: $path"
        return 0  # 不中断后续模块
    fi

    log "────── 执行: $module ──────"
    local before_errors=$MODULE_ERRORS

    # 在子shell中执行, 任何崩溃都不影响主进程
    (
        # 子shell中也不要 set -e
        set +e
        source "$path"
    )
    local exit_code=$?

    if [[ $exit_code -ne 0 ]]; then
        error "模块 ${module} 退出码: ${exit_code} — 已跳过, 不影响后续"
    fi
    return 0  # 始终返回成功, 不中断流程
}

#========================= 菜单 =========================#
show_banner() {
    echo -e "${CYAN}"
    cat << 'EOF'

   ██╗   ██╗██████╗ ███████╗    ████████╗ ██████╗  ██████╗ ██╗
   ██║   ██║██╔══██╗██╔════╝    ╚══██╔══╝██╔═══██╗██╔═══██╗██║
   ██║   ██║██████╔╝███████╗       ██║   ██║   ██║██║   ██║██║
   ╚██╗ ██╔╝██╔═══╝ ╚════██║       ██║   ██║   ██║██║   ██║██║
    ╚████╔╝ ██║     ███████║       ██║   ╚██████╔╝╚██████╔╝███████╗
     ╚═══╝  ╚═╝     ╚══════╝       ╚═╝    ╚═════╝  ╚═════╝ ╚══════╝
                                                            v3.2
EOF
    echo -e "${NC}"
}

show_menu() {
    clear
    show_banner
    echo -e "  ${WHITE}${BOLD}Debian 12 全能VPS测试 & 优化工具  |  兼容 1Panel/Docker${NC}"
    echo ""
    echo -e "  ${CYAN}━━━━━━━━━━━━━━━ 🔍 性能测试 ━━━━━━━━━━━━━━━${NC}"
    echo -e "  ${WHITE}[T1]${NC}  📊 服务器硬件/系统信息总览"
    echo -e "  ${WHITE}[T2]${NC}  🧮 CPU 基准测试"
    echo -e "  ${WHITE}[T3]${NC}  🧠 内存读写基准测试"
    echo -e "  ${WHITE}[T4]${NC}  💾 磁盘 I/O 性能测试"
    echo -e "  ${WHITE}[T5]${NC}  🌐 网络带宽测速 (三网/国际)"
    echo -e "  ${WHITE}[T6]${NC}  🗺️  路由追踪/网络延迟测试"
    echo -e "  ${WHITE}[T7]${NC}  🔍 IP质量/流媒体解锁检测"
    echo -e "  ${WHITE}[T8]${NC}  🏆 综合跑分 (YABS/Geekbench)"
    echo -e "  ${WHITE}[TA]${NC}  ${GREEN}🚀 全部测试 一键跑完${NC}"
    echo ""
    echo -e "  ${CYAN}━━━━━━━━━━━━━━━ ⚡ 系统优化 ━━━━━━━━━━━━━━━${NC}"
    echo -e "  ${WHITE}[1]${NC}   📦 系统基础优化 (含时区)"
    echo -e "  ${WHITE}[2]${NC}   ⚙️  内核参数深度优化     ${WHITE}[3]${NC}  🌊 BBR拥塞控制"
    echo -e "  ${WHITE}[4]${NC}   📈 资源限制优化          ${WHITE}[5]${NC}  🔒 安全加固"
    echo -e "  ${WHITE}[6]${NC}   🔑 SSH安全加固           ${WHITE}[7]${NC}  🧱 nftables防火墙"
    echo -e "  ${WHITE}[8]${NC}   🔧 自动维护               ${WHITE}[9]${NC}  💿 磁盘I/O优化"
    echo -e "  ${WHITE}[10]${NC}  🔌 网卡优化              ${WHITE}[11]${NC} 🌍 DNS优化"
    echo -e "  ${WHITE}[12]${NC}  🧠 内存/ZRAM/Swap        ${WHITE}[13]${NC} 🖥️  CPU调度优化"
    echo -e "  ${WHITE}[OA]${NC}  ${GREEN}🚀 全部优化 一键执行${NC}"
    echo ""
    echo -e "  ${CYAN}━━━━━━━━━━━━━━━ 🛠️  工具 ━━━━━━━━━━━━━━━━━${NC}"
    echo -e "  ${WHITE}[TZ]${NC}  🕐 时区设置   ${WHITE}[S]${NC}  📋 系统状态   ${WHITE}[R]${NC}  ⏪ 回滚   ${WHITE}[0]${NC}  ❌ 退出"
    echo ""
}

run_all_tests() {
    header "🔍 全面性能测试开始"
    install_test_deps
    local tests=(
        "T01-system-info.sh" "T02-cpu-bench.sh" "T03-memory-bench.sh"
        "T04-disk-bench.sh" "T05-network-speed.sh" "T06-network-route.sh"
        "T07-ip-quality.sh" "T08-full-bench.sh"
    )
    local total=${#tests[@]} i=0
    for t in "${tests[@]}"; do
        ((i++))
        progress_bar "$i" "$total"
        run_module "$t" "$TESTS_DIR"
        divider
    done
    header "🔍 全部测试完成 — 报告: $REPORT_FILE"
}

run_all_optimize() {
    header "⚡ 全面优化开始"
    [[ -z "${SELECTED_TIMEZONE:-}" ]] && select_timezone

    local mods=(
        "01-system-base.sh" "02-kernel-params.sh" "03-bbr.sh"
        "04-ulimit.sh" "05-security.sh" "06-ssh-hardening.sh"
        "07-firewall.sh" "08-auto-maintenance.sh" "09-io-disk.sh"
        "10-network-interface.sh" "11-dns-optimize.sh" "12-memory-zram.sh"
        "13-cpu-scheduler.sh"
    )
    local total=${#mods[@]} i=0
    MODULE_ERRORS=0
    for m in "${mods[@]}"; do
        ((i++))
        progress_bar "$i" "$total"
        run_module "$m" "$MODULES_DIR"
        divider
    done

    echo ""
    if [[ $MODULE_ERRORS -gt 0 ]]; then
        warn "优化完成, 但有 ${MODULE_ERRORS} 个非致命错误 (详见日志)"
    fi
    header "✅ 全部优化完成!"
    echo -e "  ${GREEN}日志: ${LOG_FILE}${NC}"
    echo -e "  ${GREEN}备份: ${BACKUP_DIR}${NC}"
    echo -e "  ${YELLOW}建议重启: reboot${NC}"
}

show_status() {
    header "📋 当前系统优化状态"
    echo -e "${BLUE}▎ 时区${NC}"
    echo "  $(timedatectl show --property=Timezone --value 2>/dev/null || cat /etc/timezone 2>/dev/null || echo N/A) | $(date '+%Y-%m-%d %H:%M:%S %Z')"
    echo -e "${BLUE}▎ BBR${NC}"
    echo "  拥塞: $(sysctl -n net.ipv4.tcp_congestion_control 2>/dev/null || echo N/A) | 队列: $(sysctl -n net.core.default_qdisc 2>/dev/null || echo N/A)"
    echo -e "${BLUE}▎ 文件描述符${NC}"
    echo "  soft: $(ulimit -Sn) | hard: $(ulimit -Hn) | 系统: $(sysctl -n fs.file-max 2>/dev/null || echo N/A)"
    echo -e "${BLUE}▎ 网络${NC}"
    echo "  somaxconn: $(sysctl -n net.core.somaxconn 2>/dev/null || echo N/A) | backlog: $(sysctl -n net.core.netdev_max_backlog 2>/dev/null || echo N/A)"
    echo -e "${BLUE}▎ 内存${NC}"
    free -h 2>/dev/null | grep -E "Mem|Swap" | sed 's/^/  /'
    echo "  swappiness: $(sysctl -n vm.swappiness 2>/dev/null || echo N/A) | ZRAM: $(lsblk 2>/dev/null | grep -c zram || echo 0) 设备"
    echo -e "${BLUE}▎ 安全${NC}"
    echo "  Fail2Ban: $(systemctl is-active fail2ban 2>/dev/null || echo 未运行) | nftables: $(systemctl is-active nftables 2>/dev/null || echo 未运行)"
    echo -e "${BLUE}▎ 连接${NC}"
    ss -s 2>/dev/null | head -5 | sed 's/^/  /'
}

#========================= 主函数 =========================#
main() {
    check_root
    check_os
    mkdir -p "$LOG_DIR" "$BACKUP_DIR" "$MODULES_DIR" "$TESTS_DIR" \
             "$CONFIG_DIR" "$REPORT_DIR" "$TOOL_DIR"

    case "${1:-}" in
        --test|-t)   install_test_deps; run_all_tests; exit 0 ;;
        --all|-a)    run_all_optimize; exit 0 ;;
        --full|-f)   install_test_deps; run_all_tests; run_all_optimize; exit 0 ;;
    esac

    while true; do
        show_menu
        read -rp "  请选择: " choice
        case "$choice" in
            [Tt]1)    install_test_deps; run_module "T01-system-info.sh" "$TESTS_DIR" ;;
            [Tt]2)    install_test_deps; run_module "T02-cpu-bench.sh" "$TESTS_DIR" ;;
            [Tt]3)    install_test_deps; run_module "T03-memory-bench.sh" "$TESTS_DIR" ;;
            [Tt]4)    install_test_deps; run_module "T04-disk-bench.sh" "$TESTS_DIR" ;;
            [Tt]5)    install_test_deps; run_module "T05-network-speed.sh" "$TESTS_DIR" ;;
            [Tt]6)    install_test_deps; run_module "T06-network-route.sh" "$TESTS_DIR" ;;
            [Tt]7)    install_test_deps; run_module "T07-ip-quality.sh" "$TESTS_DIR" ;;
            [Tt]8)    install_test_deps; run_module "T08-full-bench.sh" "$TESTS_DIR" ;;
            [Tt][Aa]) run_all_tests ;;
            1)        run_module "01-system-base.sh" "$MODULES_DIR" ;;
            2)        run_module "02-kernel-params.sh" "$MODULES_DIR" ;;
            3)        run_module "03-bbr.sh" "$MODULES_DIR" ;;
            4)        run_module "04-ulimit.sh" "$MODULES_DIR" ;;
            5)        run_module "05-security.sh" "$MODULES_DIR" ;;
            6)        run_module "06-ssh-hardening.sh" "$MODULES_DIR" ;;
            7)        run_module "07-firewall.sh" "$MODULES_DIR" ;;
            8)        run_module "08-auto-maintenance.sh" "$MODULES_DIR" ;;
            9)        run_module "09-io-disk.sh" "$MODULES_DIR" ;;
            10)       run_module "10-network-interface.sh" "$MODULES_DIR" ;;
            11)       run_module "11-dns-optimize.sh" "$MODULES_DIR" ;;
            12)       run_module "12-memory-zram.sh" "$MODULES_DIR" ;;
            13)       run_module "13-cpu-scheduler.sh" "$MODULES_DIR" ;;
            [Oo][Aa]) run_all_optimize ;;
            [Tt][Zz]) select_timezone ;;
            [Ss])     show_status ;;
            [Rr])     source "${SCRIPT_DIR}/rollback.sh" ;;
            0)        echo -e "${GREEN}退出${NC}"; exit 0 ;;
            *)        warn "无效选择: $choice" ;;
        esac
        echo ""; read -rp "  按 Enter 继续..."
    done
}

main "$@"
