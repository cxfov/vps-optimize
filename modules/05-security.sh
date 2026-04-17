#!/usr/bin/env bash
############################################################################
# modules/05-security.sh - 系统安全加固 (修正版)
# 修复: perf_event_paranoid 值从3改为2 (Debian 12默认内核最大支持2)
############################################################################

header "模块 05: 系统安全加固"

#===========================================================================
# 1. Fail2Ban
#===========================================================================
log "安装配置 Fail2Ban..."
apt-get install -y fail2ban

backup_file /etc/fail2ban/jail.local

cat > /etc/fail2ban/jail.local << 'EOF'
[DEFAULT]
bantime = 3600
findtime = 600
maxretry = 5
banaction = nftables-multiport
banaction_allports = nftables-allports
ignoreip = 127.0.0.1/8 ::1
bantime.increment = true
bantime.factor = 2
bantime.maxtime = 604800
backend = systemd

[sshd]
enabled = true
port = ssh
filter = sshd
maxretry = 3
bantime = 7200
findtime = 300

[sshd-ddos]
enabled = true
port = ssh
filter = sshd
maxretry = 6
findtime = 60
bantime = 86400

[nginx-http-auth]
enabled = false
port = http,https
filter = nginx-http-auth
maxretry = 5

[nginx-botsearch]
enabled = false
port = http,https
filter = nginx-botsearch
maxretry = 2

[nginx-limit-req]
enabled = false
port = http,https
filter = nginx-limit-req
maxretry = 10
findtime = 60
bantime = 3600
EOF

cat > /etc/fail2ban/filter.d/sshd-aggressive.conf << 'EOF'
[Definition]
failregex = ^.* Failed .* from <HOST>.*$
            ^.* Invalid user .* from <HOST>.*$
            ^.* Connection closed by authenticating user .* <HOST>.*$
            ^.* Disconnected from authenticating user .* <HOST>.*$
ignoreregex =
EOF

systemctl enable fail2ban
systemctl restart fail2ban
log "Fail2Ban 状态:"
fail2ban-client status 2>/dev/null || true

#===========================================================================
# 2. 内核安全 (修正 perf_event_paranoid)
#===========================================================================
log "应用额外安全内核参数..."

cat > /etc/sysctl.d/98-security.conf << 'EOF'
kernel.kptr_restrict = 2
kernel.dmesg_restrict = 1
kernel.yama.ptrace_scope = 2
# 修正: Debian 12 默认内核最大支持 2, 值3仅特定内核
kernel.perf_event_paranoid = 2
kernel.unprivileged_bpf_disabled = 1

fs.protected_hardlinks = 1
fs.protected_symlinks = 1
fs.protected_fifos = 2
fs.protected_regular = 2
EOF

sysctl --system 2>&1 | tail -3

#===========================================================================
# 3. 禁用不必要内核模块
#===========================================================================
log "禁用不必要的内核模块..."

cat > /etc/modprobe.d/security-blacklist.conf << 'EOF'
install cramfs /bin/true
install freevxfs /bin/true
install hfs /bin/true
install hfsplus /bin/true
install jffs2 /bin/true
install squashfs /bin/true
install udf /bin/true
install dccp /bin/true
install sctp /bin/true
install rds /bin/true
install tipc /bin/true
install usb-storage /bin/true
install bluetooth /bin/true
install btusb /bin/true
EOF

#===========================================================================
# 4. 自动安全更新
#===========================================================================
log "配置自动安全更新..."
apt-get install -y unattended-upgrades apt-listchanges

cat > /etc/apt/apt.conf.d/50unattended-upgrades << 'EOF'
Unattended-Upgrade::Allowed-Origins {
    "${distro_id}:${distro_codename}";
    "${distro_id}:${distro_codename}-security";
};
Unattended-Upgrade::AutoFixInterruptedDpkg "true";
Unattended-Upgrade::MinimalSteps "true";
Unattended-Upgrade::Remove-Unused-Kernel-Packages "true";
Unattended-Upgrade::Remove-New-Unused-Dependencies "true";
Unattended-Upgrade::Remove-Unused-Dependencies "true";
Unattended-Upgrade::Automatic-Reboot "false";
Unattended-Upgrade::SyslogEnable "true";
EOF

cat > /etc/apt/apt.conf.d/20auto-upgrades << 'EOF'
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
APT::Periodic::Download-Upgradeable-Packages "1";
APT::Periodic::AutocleanInterval "7";
EOF

systemctl enable unattended-upgrades
systemctl restart unattended-upgrades

#===========================================================================
# 5-7 保持原样
#===========================================================================
log "加固临时目录权限..."
chmod 1777 /tmp
chmod 1777 /var/tmp

log "配置基础审计..."
if apt-get install -y auditd 2>/dev/null; then
    mkdir -p /etc/audit/rules.d
    cat > /etc/audit/rules.d/security.rules << 'AUDITEOF'
-w /etc/passwd -p wa -k identity
-w /etc/group -p wa -k identity
-w /etc/shadow -p wa -k identity
-w /etc/sudoers -p wa -k sudoers
-w /etc/ssh/sshd_config -p wa -k sshd_config
-w /var/log/auth.log -p wa -k auth_log
-w /etc/crontab -p wa -k cron
-w /etc/cron.d -p wa -k cron
-w /etc/hosts -p wa -k network
-w /etc/sysctl.conf -p wa -k sysctl
-w /etc/sysctl.d -p wa -k sysctl
AUDITEOF
    systemctl enable auditd 2>/dev/null || true
    systemctl restart auditd 2>/dev/null || true
fi

log "加强密码策略..."
sed -i 's/^PASS_MAX_DAYS.*/PASS_MAX_DAYS   90/' /etc/login.defs
sed -i 's/^PASS_MIN_DAYS.*/PASS_MIN_DAYS   7/' /etc/login.defs
sed -i 's/^PASS_MIN_LEN.*/PASS_MIN_LEN    12/' /etc/login.defs
sed -i 's/^PASS_WARN_AGE.*/PASS_WARN_AGE   14/' /etc/login.defs

log "✅ 系统安全加固完成"
