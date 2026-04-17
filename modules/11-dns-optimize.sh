#!/usr/bin/env bash
############################################################################
# modules/11-dns-optimize.sh - DNS (v3.2 修复错误处理)
############################################################################

header "模块 11: DNS 解析优化"

backup_file /etc/resolv.conf

# 修正: 用变量接住返回值, 不让 grep/systemctl 非零退出脚本
local resolved_available="no"
if systemctl list-unit-files 2>/dev/null | grep -q "systemd-resolved"; then
    resolved_available="yes"
fi

if [[ "$resolved_available" == "yes" ]]; then
    log "使用 systemd-resolved 作为本地DNS缓存"

    mkdir -p /etc/systemd/resolved.conf.d
    cat > /etc/systemd/resolved.conf.d/optimize.conf << 'EOF'
[Resolve]
DNS=1.1.1.1#cloudflare-dns.com 8.8.8.8#dns.google 9.9.9.9#dns.quad9.net
FallbackDNS=223.5.5.5 119.29.29.29 208.67.222.222
DNSOverTLS=opportunistic
DNSSEC=allow-downgrade
Cache=yes
CacheFromLocalhost=yes
Domains=~.
MulticastDNS=no
LLMNR=no
DNSStubListener=yes
EOF

    systemctl enable systemd-resolved 2>/dev/null || true
    systemctl restart systemd-resolved 2>/dev/null || true

    if [[ ! -L /etc/resolv.conf ]]; then
        ln -sf /run/systemd/resolve/stub-resolv.conf /etc/resolv.conf 2>/dev/null || true
    fi
else
    log "直接配置 DNS"
    cat > /etc/resolv.conf << 'EOF'
nameserver 1.1.1.1
nameserver 8.8.8.8
nameserver 223.5.5.5
options edns0 trust-ad timeout:2 attempts:3 rotate
EOF
    chattr +i /etc/resolv.conf 2>/dev/null || true
fi

# Docker 环境 dnsmasq
local docker_active="no"
command -v docker &>/dev/null && docker_active="yes"
local resolved_running="no"
systemctl is-active systemd-resolved &>/dev/null && resolved_running="yes"

if [[ "$docker_active" == "yes" ]] && [[ "$resolved_running" != "yes" ]]; then
    apt-get install -y -qq dnsmasq 2>/dev/null || true
    if command -v dnsmasq &>/dev/null; then
        backup_file /etc/dnsmasq.conf
        cat > /etc/dnsmasq.d/optimize.conf << 'EOF'
cache-size=10000
neg-ttl=600
server=1.1.1.1
server=8.8.8.8
server=223.5.5.5
listen-address=127.0.0.1
bind-interfaces
domain-needed
bogus-priv
dns-forward-max=1000
EOF
        systemctl enable dnsmasq 2>/dev/null || true
        systemctl restart dnsmasq 2>/dev/null || true
    fi
fi

# DNS 预热
log "预热 DNS..."
local domain
for domain in google.com github.com cloudflare.com docker.io debian.org; do
    dig +short "$domain" > /dev/null 2>&1 &
done
wait

# nsswitch
backup_file /etc/nsswitch.conf
if grep -q "^hosts:" /etc/nsswitch.conf 2>/dev/null; then
    sed -i 's/^hosts:.*/hosts:          files dns/' /etc/nsswitch.conf 2>/dev/null || true
fi

# 性能测试
log "DNS 解析测试:"
for domain in google.com github.com cloudflare.com; do
    local start end ms
    start=$(date +%s%N)
    dig +short "$domain" > /dev/null 2>&1
    end=$(date +%s%N)
    ms=$(( (end - start) / 1000000 ))
    echo "  $domain: ${ms}ms"
done

log "✅ DNS 优化完成"
