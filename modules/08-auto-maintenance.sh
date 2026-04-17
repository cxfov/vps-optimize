#!/usr/bin/env bash
############################################################################
# modules/08-auto-maintenance.sh - 自动维护 (修正版)
# 修复: docker system prune --volumes 可误删数据, 改为安全模式
############################################################################

header "模块 08: 自动维护任务配置"

log "创建系统自动清理脚本..."

# 修正: 移除 --volumes 防止误删数据库卷
cat > /usr/local/bin/system-cleanup.sh << 'EOF'
#!/bin/bash
LOG="/var/log/system-cleanup.log"
echo "=== 清理开始: $(date) ===" >> "$LOG"

apt-get autoremove -y >> "$LOG" 2>&1
apt-get autoclean -y >> "$LOG" 2>&1
journalctl --vacuum-time=14d --vacuum-size=256M >> "$LOG" 2>&1

find /tmp -type f -atime +7 -delete 2>/dev/null
find /var/tmp -type f -atime +7 -delete 2>/dev/null

if command -v docker &>/dev/null; then
    # 安全清理: 仅清理悬空镜像和停止的容器, 不删除 volumes
    docker container prune -f >> "$LOG" 2>&1
    docker image prune -f >> "$LOG" 2>&1
    docker network prune -f >> "$LOG" 2>&1
    docker builder prune -f --keep-storage=2GB >> "$LOG" 2>&1
    # 清理30天以上未使用的镜像 (不含 volumes)
    docker image prune -a --filter "until=720h" -f >> "$LOG" 2>&1
fi

echo "--- 磁盘使用 ---" >> "$LOG"
df -h >> "$LOG"
echo "=== 清理完成: $(date) ===" >> "$LOG"
echo "" >> "$LOG"
EOF
chmod +x /usr/local/bin/system-cleanup.sh

log "创建安全检查脚本..."
cat > /usr/local/bin/security-check.sh << 'EOF'
#!/bin/bash
LOG="/var/log/security-check.log"
echo "=== 安全检查: $(date) ===" >> "$LOG"

echo "--- 最近失败的登录尝试 ---" >> "$LOG"
grep "Failed password" /var/log/auth.log 2>/dev/null | tail -20 >> "$LOG"

SUID_LOG="/var/log/suid-files.prev"
SUID_CURRENT=$(mktemp)
find / -perm -4000 -type f 2>/dev/null | sort > "$SUID_CURRENT"

if [[ -f "$SUID_LOG" ]]; then
    NEW_SUID=$(diff "$SUID_LOG" "$SUID_CURRENT" | grep "^>" | awk '{print $2}')
    if [[ -n "$NEW_SUID" ]]; then
        echo "⚠️ 发现新增 SUID 文件:" >> "$LOG"
        echo "$NEW_SUID" >> "$LOG"
    fi
fi
cp "$SUID_CURRENT" "$SUID_LOG"
rm -f "$SUID_CURRENT"

echo "--- 当前监听端口 ---" >> "$LOG"
ss -tlnp >> "$LOG"

DISK_USAGE=$(df / | awk 'NR==2 {print $5}' | tr -d '%')
if [[ "$DISK_USAGE" -gt 85 ]]; then
    echo "⚠️ 磁盘使用率过高: ${DISK_USAGE}%" >> "$LOG"
fi

if command -v fail2ban-client &>/dev/null; then
    echo "--- Fail2Ban 状态 ---" >> "$LOG"
    fail2ban-client status >> "$LOG" 2>&1
    fail2ban-client status sshd >> "$LOG" 2>&1
fi

echo "=== 检查完成: $(date) ===" >> "$LOG"
echo "" >> "$LOG"
EOF
chmod +x /usr/local/bin/security-check.sh

log "创建性能监控脚本..."
cat > /usr/local/bin/perf-monitor.sh << 'EOF'
#!/bin/bash
LOG="/var/log/perf-monitor.log"
TIMESTAMP=$(date '+%Y-%m-%d %H:%M:%S')

LOAD=$(cat /proc/loadavg | awk '{print $1,$2,$3}')
MEMORY=$(free -m | awk 'NR==2{printf "used=%sMB total=%sMB usage=%.1f%%", $3, $2, $3*100/$2}')
DISK=$(df -h / | awk 'NR==2{printf "used=%s total=%s usage=%s", $3, $2, $5}')
CONNECTIONS=$(ss -t 2>/dev/null | wc -l)
FD_USED=$(cat /proc/sys/fs/file-nr | awk '{print $1}')

echo "${TIMESTAMP} | load=${LOAD} | mem=${MEMORY} | disk=${DISK} | conns=${CONNECTIONS} | fd=${FD_USED}" >> "$LOG"
find /var/log -name "perf-monitor.log.*" -mtime +30 -delete 2>/dev/null
EOF
chmod +x /usr/local/bin/perf-monitor.sh

log "配置日志轮转..."
cat > /etc/logrotate.d/vps-optimize << 'EOF'
/var/log/system-cleanup.log
/var/log/security-check.log
/var/log/perf-monitor.log {
    weekly
    rotate 8
    compress
    delaycompress
    missingok
    notifempty
    create 0640 root root
}
EOF

log "配置定时任务..."
cat > /etc/cron.d/vps-maintenance << 'EOF'
SHELL=/bin/bash
PATH=/usr/local/sbin:/usr/local/bin:/sbin:/bin:/usr/sbin:/usr/bin

0 * * * * root /usr/local/bin/perf-monitor.sh
0 3 * * * root /usr/local/bin/security-check.sh
0 4 * * 0 root /usr/local/bin/system-cleanup.sh
0 */6 * * * root chronyc makestep > /dev/null 2>&1
EOF
chmod 644 /etc/cron.d/vps-maintenance

log "创建系统状态速览命令..."
cat > /usr/local/bin/sysinfo << 'SYSEOF'
#!/bin/bash
CYAN='\033[0;36m'; GREEN='\033[0;32m'; NC='\033[0m'

echo -e "${CYAN}╔══════════════════════════════════════════════════════════╗${NC}"
echo -e "${CYAN}║              系 统 状 态 速 览                          ║${NC}"
echo -e "${CYAN}╚══════════════════════════════════════════════════════════╝${NC}"

echo -e "\n${GREEN}▎ 基本信息${NC}"
echo "  主机名:    $(hostname)"
echo "  系统:      $(grep PRETTY_NAME /etc/os-release | cut -d'"' -f2)"
echo "  内核:      $(uname -r)"
echo "  时区:      $(timedatectl show --property=Timezone --value 2>/dev/null || cat /etc/timezone 2>/dev/null)"
echo "  时间:      $(date '+%Y-%m-%d %H:%M:%S %Z')"
echo "  已运行:    $(uptime -p)"

echo -e "\n${GREEN}▎ CPU & 负载${NC}"
echo "  CPU:       $(grep 'model name' /proc/cpuinfo | head -1 | cut -d':' -f2 | xargs) x $(nproc)"
echo "  负载:      $(cat /proc/loadavg | awk '{print $1, $2, $3}')"

echo -e "\n${GREEN}▎ 内存${NC}"
free -h | awk 'NR==2{printf "  Mem:  %s / %s\n", $3, $2}'
free -h | awk 'NR==3{if($2!="0B" && $2!="0") printf "  Swap: %s / %s\n", $3, $2}'

echo -e "\n${GREEN}▎ 磁盘${NC}"
df -h / | awk 'NR==2{printf "  使用: %s / %s (%s)\n", $3, $2, $5}'

echo -e "\n${GREEN}▎ 网络${NC}"
echo "  公网IP:    $(curl -s --max-time 3 ip.sb 2>/dev/null || echo 'N/A')"
echo "  连接数:    $(ss -t 2>/dev/null | wc -l)"
echo "  BBR:       $(sysctl -n net.ipv4.tcp_congestion_control 2>/dev/null)"

echo -e "\n${GREEN}▎ 安全${NC}"
echo "  Fail2Ban:  $(systemctl is-active fail2ban 2>/dev/null || echo '未运行')"
echo "  防火墙:    $(systemctl is-active nftables 2>/dev/null || echo '未运行')"
echo "  SSH端口:   $(grep -rh '^Port' /etc/ssh/sshd_config /etc/ssh/sshd_config.d/ 2>/dev/null | tail -1 | awk '{print $2}' || echo '22')"

if command -v docker &>/dev/null; then
    echo -e "\n${GREEN}▎ Docker${NC}"
    echo "  容器数:    $(docker ps -q 2>/dev/null | wc -l) 运行中 / $(docker ps -aq 2>/dev/null | wc -l) 总计"
fi
echo ""
SYSEOF
chmod +x /usr/local/bin/sysinfo

log "✅ 自动维护任务配置完成"
echo "  使用 'sysinfo' 命令快速查看系统状态"
