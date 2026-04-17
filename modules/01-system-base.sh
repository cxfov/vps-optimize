#!/usr/bin/env bash
############################################################################
# modules/01-system-base.sh - 系统基础优化（修正版）
############################################################################

header "模块 01: 系统基础优化"

#--- 1. 时区设置: 智能识别 + 用户选择 ---#
if [[ -z "${SELECTED_TIMEZONE:-}" ]]; then
    # 单独执行本模块时才调用时区选择
    if declare -f select_timezone &>/dev/null; then
        select_timezone
    else
        # 降级: 简单识别并让用户确认
        local current_tz
        current_tz=$(timedatectl show --property=Timezone --value 2>/dev/null || echo "UTC")
        log "当前时区: $current_tz"
        echo -e "  ${WHITE}[1]${NC} 保持当前: ${CYAN}${current_tz}${NC}"
        echo -e "  ${WHITE}[2]${NC} 使用 UTC"
        echo -e "  ${WHITE}[3]${NC} 手动输入"
        read -rp "  选择 [1-3] (默认1): " tz_input
        case "${tz_input:-1}" in
            2) timedatectl set-timezone UTC ;;
            3) read -rp "  输入时区: " custom_tz
               [[ -f "/usr/share/zoneinfo/$custom_tz" ]] && timedatectl set-timezone "$custom_tz" || warn "无效时区" ;;
        esac
    fi
else
    log "使用已选择的时区: $SELECTED_TIMEZONE"
    timedatectl set-timezone "$SELECTED_TIMEZONE"
fi

timedatectl set-ntp true
log "时区: $(timedatectl show --property=Timezone --value 2>/dev/null) | 时间: $(date '+%Y-%m-%d %H:%M:%S %Z')"

#--- 2. 更新系统 ---#
log "更新系统软件包..."
export DEBIAN_FRONTEND=noninteractive
apt-get update -y
apt-get upgrade -y -o Dpkg::Options::="--force-confdef" -o Dpkg::Options::="--force-confold"
apt-get dist-upgrade -y -o Dpkg::Options::="--force-confdef" -o Dpkg::Options::="--force-confold"

#--- 3. 安装基础工具 ---#
log "安装基础工具包..."
apt-get install -y \
    curl wget git vim nano htop iftop iotop bmon \
    net-tools iproute2 dnsutils mtr-tiny traceroute \
    lsof strace sysstat vnstat \
    unzip zip p7zip-full xz-utils \
    apt-transport-https ca-certificates gnupg \
    software-properties-common \
    cron logrotate rsyslog \
    sudo tmux screen \
    jq tree ncdu \
    haveged chrony ethtool conntrack bc

#--- 4. 启用 haveged ---#
log "启用 haveged 增强系统熵..."
systemctl enable --now haveged

#--- 5. 配置 chrony ---#
log "配置 chrony NTP 时间同步..."
backup_file /etc/chrony/chrony.conf

cat > /etc/chrony/chrony.conf << 'EOF'
pool ntp.aliyun.com iburst maxsources 4
pool cn.ntp.org.cn iburst maxsources 4
pool time.cloudflare.com iburst maxsources 2
pool pool.ntp.org iburst maxsources 4

driftfile /var/lib/chrony/chrony.drift
makestep 1.0 3
rtcsync
logdir /var/log/chrony
minsources 2
EOF

systemctl restart chrony
systemctl enable chrony

#--- 6. 优化 journald ---#
log "优化 systemd-journald 日志..."
backup_file /etc/systemd/journald.conf

mkdir -p /etc/systemd/journald.conf.d
cat > /etc/systemd/journald.conf.d/optimize.conf << 'EOF'
[Journal]
SystemMaxUse=256M
RuntimeMaxUse=64M
SystemMaxFileSize=32M
MaxRetentionSec=2week
ForwardToSyslog=no
Compress=yes
EOF

systemctl restart systemd-journald

#--- 7. bash 历史记录 ---#
log "优化 bash 历史记录..."
cat > /etc/profile.d/history-optimize.sh << 'HISTEOF'
export HISTSIZE=10000
export HISTFILESIZE=20000
export HISTTIMEFORMAT="%Y-%m-%d %H:%M:%S  "
export HISTCONTROL=ignoredups:ignorespace:erasedups
shopt -s histappend
export PROMPT_COMMAND="history -a; ${PROMPT_COMMAND:-}"
HISTEOF

#--- 8. vim 默认设置 ---#
log "配置 vim..."
cat > /etc/vim/vimrc.local << 'EOF'
set nocompatible
set encoding=utf-8
syntax on
set number
set tabstop=4
set shiftwidth=4
set expandtab
set autoindent
set hlsearch
set incsearch
set ignorecase
set smartcase
set showmatch
set wildmenu
set laststatus=2
set ruler
set backspace=indent,eol,start
set pastetoggle=<F2>
EOF

#--- 9. 清理 ---#
log "清理无用软件包..."
apt-get autoremove -y
apt-get autoclean -y

#--- 10. 禁用不必要服务 ---#
log "禁用不必要的服务..."
local svc
for svc in bluetooth.service ModemManager.service avahi-daemon.service cups.service cups-browsed.service; do
    if systemctl list-unit-files 2>/dev/null | grep -q "^${svc}"; then
        systemctl disable --now "$svc" 2>/dev/null && log "  已禁用: $svc"
    fi
done

log "✅ 系统基础优化完成"
