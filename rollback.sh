#!/usr/bin/env bash
############################################################################
# rollback.sh - 完整回滚脚本 (修正版)
# 修复: 补全遗漏的清理条目
############################################################################

set -euo pipefail

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'
CYAN='\033[0;36m'; WHITE='\033[1;37m'; NC='\033[0m'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BACKUPS_BASE="${SCRIPT_DIR}/backups"

echo -e "${CYAN}"
cat << 'EOF'
    ╔═══════════════════════════════════════════════════╗
    ║           回 滚 优 化 更 改                       ║
    ╚═══════════════════════════════════════════════════╝
EOF
echo -e "${NC}"

echo -e "${WHITE}可用的备份:${NC}"
if [[ -d "$BACKUPS_BASE" ]] && [[ -n "$(ls -A "$BACKUPS_BASE" 2>/dev/null)" ]]; then
    ls -1t "$BACKUPS_BASE" | head -10 | nl
else
    echo -e "${RED}没有找到备份${NC}"
    exit 1
fi

echo ""
read -rp "输入备份编号或目录名: " input

if [[ "$input" =~ ^[0-9]+$ ]]; then
    BACKUP_NAME=$(ls -1t "$BACKUPS_BASE" | sed -n "${input}p")
else
    BACKUP_NAME="$input"
fi

BACKUP_DIR="${BACKUPS_BASE}/${BACKUP_NAME}"
[[ ! -d "$BACKUP_DIR" ]] && { echo -e "${RED}备份不存在${NC}"; exit 1; }

echo -e "\n${YELLOW}将回滚:${NC}"
find "$BACKUP_DIR" -type f | while read -r f; do
    echo "  ${f#"$BACKUP_DIR"}"
done

echo ""
read -rp "确认回滚? (y/N): " confirm
[[ "$confirm" != "y" && "$confirm" != "Y" ]] && { echo "取消"; exit 0; }

find "$BACKUP_DIR" -type f | while read -r f; do
    original="${f#"$BACKUP_DIR"}"
    echo -e "  恢复: $original"
    mkdir -p "$(dirname "$original")"
    cp -a "$f" "$original"
done

echo -e "\n${YELLOW}清理优化配置文件...${NC}"

# 修正: 完整清理列表
FILES_TO_REMOVE=(
    # sysctl
    /etc/sysctl.d/99-vps-optimize.conf
    /etc/sysctl.d/98-security.conf
    /etc/sysctl.d/97-io-optimize.conf
    /etc/sysctl.d/96-network-advanced.conf
    /etc/sysctl.d/95-memory.conf
    /etc/sysctl.d/94-scheduler.conf
    /etc/sysctl.d/50-bbr.conf
    # systemd
    /etc/security/limits.d/99-optimize.conf
    /etc/systemd/system.conf.d/limits.conf
    /etc/systemd/user.conf.d/limits.conf
    /etc/systemd/journald.conf.d/optimize.conf
    /etc/systemd/resolved.conf.d/optimize.conf
    # ssh
    /etc/ssh/sshd_config.d/99-hardening.conf
    # cron
    /etc/cron.d/vps-maintenance
    /etc/cron.d/initcwnd
    # modules/modprobe
    /etc/modprobe.d/security-blacklist.conf
    /etc/modprobe.d/nf_conntrack.conf
    /etc/modules-load.d/tcp_bbr.conf
    /etc/modules-load.d/br_netfilter.conf
    # udev
    /etc/udev/rules.d/60-io-scheduler.rules
    # dns
    /etc/dnsmasq.d/optimize.conf
    # tmpfiles
    /etc/tmpfiles.d/thp.conf
    /etc/tmpfiles.d/cpu-governor.conf
    # logrotate
    /etc/logrotate.d/vps-optimize
    # profile
    /etc/profile.d/history-optimize.sh
    /etc/profile.d/ssh-login-notify.sh
    # 修正: 补充遗漏
    /etc/audit/rules.d/security.rules
    /etc/default/irqbalance
    # 自定义脚本
    /usr/local/bin/fw
    /usr/local/bin/sysinfo
    /usr/local/bin/system-cleanup.sh
    /usr/local/bin/security-check.sh
    /usr/local/bin/perf-monitor.sh
    /usr/local/bin/setup-rps-rfs.sh
    /usr/local/bin/setup-zram.sh
    # systemd 服务
    /etc/systemd/system/rps-rfs.service
    /etc/systemd/system/zram.service
)

for f in "${FILES_TO_REMOVE[@]}"; do
    [[ -f "$f" ]] && rm -f "$f" && echo "  删除: $f"
done

# 停止自定义服务
systemctl stop rps-rfs.service 2>/dev/null || true
systemctl disable rps-rfs.service 2>/dev/null || true
systemctl stop zram.service 2>/dev/null || true
systemctl disable zram.service 2>/dev/null || true

# 解锁 resolv.conf
chattr -i /etc/resolv.conf 2>/dev/null || true

echo -e "\n${YELLOW}重新加载服务...${NC}"
sysctl --system 2>/dev/null || true
systemctl daemon-reload
systemctl restart sshd 2>/dev/null || systemctl restart ssh 2>/dev/null || true
systemctl restart nftables 2>/dev/null || true
systemctl restart systemd-journald 2>/dev/null || true
systemctl restart systemd-resolved 2>/dev/null || true
udevadm control --reload-rules 2>/dev/null || true

echo -e "\n${GREEN}✅ 回滚完成! 建议执行: reboot${NC}"
