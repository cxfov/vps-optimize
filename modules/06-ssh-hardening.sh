#!/usr/bin/env bash
############################################################################
# modules/06-ssh-hardening.sh - SSH 安全加固 (修正版)
# 修复: 移除废弃的 Protocol 2 / ChallengeResponseAuthentication
############################################################################

header "模块 06: SSH 安全加固"

SSH_CONFIG="/etc/ssh/sshd_config"
backup_file "$SSH_CONFIG"
mkdir -p /etc/ssh/sshd_config.d

#--- 生成更强的 SSH Host Key ---#
log "重新生成 SSH Host Key (Ed25519 + RSA-4096)..."
rm -f /etc/ssh/ssh_host_*
ssh-keygen -t ed25519 -f /etc/ssh/ssh_host_ed25519_key -N "" -q
ssh-keygen -t rsa -b 4096 -f /etc/ssh/ssh_host_rsa_key -N "" -q

#--- 检测 OpenSSH 版本以决定兼容指令 ---#
local ssh_ver_full ssh_ver_major ssh_ver_minor
ssh_ver_full=$(ssh -V 2>&1 | grep -oP 'OpenSSH_\K[0-9]+\.[0-9]+')
ssh_ver_major=$(echo "$ssh_ver_full" | cut -d. -f1)
ssh_ver_minor=$(echo "$ssh_ver_full" | cut -d. -f2)
log "OpenSSH 版本: $ssh_ver_full"

# KexAlgorithms: sntrup761 需要 OpenSSH 8.5+
local kex_algos
if [[ "$ssh_ver_major" -gt 8 ]] || { [[ "$ssh_ver_major" -eq 8 ]] && [[ "$ssh_ver_minor" -ge 5 ]]; }; then
    kex_algos="sntrup761x25519-sha512@openssh.com,curve25519-sha256,curve25519-sha256@libssh.org,diffie-hellman-group16-sha512,diffie-hellman-group18-sha512"
else
    kex_algos="curve25519-sha256,curve25519-sha256@libssh.org,diffie-hellman-group16-sha512,diffie-hellman-group18-sha512"
fi

log "写入 SSH 安全加固配置..."

cat > /etc/ssh/sshd_config.d/99-hardening.conf << SSHEOF
############################################################################
# SSH 安全加固配置
# 生成时间: $(date '+%Y-%m-%d %H:%M:%S')
# OpenSSH: ${ssh_ver_full}
############################################################################

# 仅使用 IPv4
AddressFamily inet

# 注意: Protocol 2 在 OpenSSH 7.4+ 已废弃(默认且唯一)，此处不再设置

#--- Host Key ---#
HostKey /etc/ssh/ssh_host_ed25519_key
HostKey /etc/ssh/ssh_host_rsa_key

#--- 认证 ---#
LoginGraceTime 30
PermitRootLogin prohibit-password
StrictModes yes
MaxAuthTries 3
MaxSessions 10
PubkeyAuthentication yes
AuthorizedKeysFile .ssh/authorized_keys

# 初次部署保留密码登录，密钥配好后务必改为 no
PasswordAuthentication yes

PermitEmptyPasswords no
HostbasedAuthentication no
IgnoreRhosts yes
KbdInteractiveAuthentication no

#--- 安全限制 ---#
X11Forwarding no
AllowTcpForwarding yes
AllowAgentForwarding no
AllowStreamLocalForwarding no
GatewayPorts no
PermitTunnel no
PermitUserEnvironment no

#--- 会话 ---#
ClientAliveInterval 120
ClientAliveCountMax 3
MaxStartups 10:30:60
Banner none
PrintMotd no
PrintLastLog yes
UseDNS no
UsePAM yes
SyslogFacility AUTH
LogLevel VERBOSE

#--- 加密算法 ---#
KexAlgorithms ${kex_algos}
Ciphers chacha20-poly1305@openssh.com,aes256-gcm@openssh.com,aes128-gcm@openssh.com,aes256-ctr,aes192-ctr,aes128-ctr
MACs hmac-sha2-512-etm@openssh.com,hmac-sha2-256-etm@openssh.com,umac-128-etm@openssh.com
HostKeyAlgorithms ssh-ed25519,ssh-ed25519-cert-v01@openssh.com,rsa-sha2-512,rsa-sha2-512-cert-v01@openssh.com,rsa-sha2-256,rsa-sha2-256-cert-v01@openssh.com

#--- SFTP ---#
Subsystem sftp /usr/lib/openssh/sftp-server -f AUTHPRIV -l INFO
SSHEOF

#--- 登录通知 ---#
cat > /etc/profile.d/ssh-login-notify.sh << 'NOTIFYEOF'
#!/bin/bash
if [[ -n "$SSH_CONNECTION" ]]; then
    LOGIN_IP=$(echo "$SSH_CONNECTION" | awk '{print $1}')
    logger -t ssh-login "User=$(whoami) IP=${LOGIN_IP} Time=$(date '+%Y-%m-%d %H:%M:%S')"
fi
NOTIFYEOF
chmod +x /etc/profile.d/ssh-login-notify.sh

#--- 移除弱 DH 模数 ---#
log "移除弱 Diffie-Hellman 模数..."
if [[ -f /etc/ssh/moduli ]]; then
    awk '$5 >= 3071' /etc/ssh/moduli > /etc/ssh/moduli.safe
    if [[ -s /etc/ssh/moduli.safe ]]; then
        mv /etc/ssh/moduli.safe /etc/ssh/moduli
    else
        rm -f /etc/ssh/moduli.safe
        warn "没有足够的大模数，保留原文件"
    fi
fi

#--- 验证 ---#
log "验证 SSH 配置..."
if sshd -t 2>&1; then
    log "SSH 配置验证通过"
    systemctl reload sshd 2>/dev/null || systemctl reload ssh 2>/dev/null
    log "SSH 服务已重新加载"
else
    error "SSH 配置存在错误! 正在回滚..."
    rm -f /etc/ssh/sshd_config.d/99-hardening.conf
    cp "${BACKUP_DIR}/etc/ssh/sshd_config" "$SSH_CONFIG" 2>/dev/null || true
    systemctl reload sshd 2>/dev/null || systemctl reload ssh 2>/dev/null
    error "SSH 配置已回滚"
    return 1
fi

echo ""
warn "⚠️  重要提示："
echo -e "  1. 当前仍${YELLOW}允许密码登录${NC}，请先配置 SSH 密钥"
echo -e "  2. 密钥配好后将 PasswordAuthentication 改为 ${RED}no${NC}"
echo ""

log "✅ SSH 安全加固完成"
