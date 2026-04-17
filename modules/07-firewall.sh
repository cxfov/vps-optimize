#!/usr/bin/env bash
############################################################################
# modules/07-firewall.sh - nftables (v3.2 修正规则顺序)
# 修复: SYN限速不再放在端口过滤之前, 改为限速丢弃保护
############################################################################

header "模块 07: nftables 防火墙配置"

CURRENT_SSH_PORT=$(grep -rhE "^Port " /etc/ssh/sshd_config /etc/ssh/sshd_config.d/ 2>/dev/null | tail -1 | awk '{print $2}')
CURRENT_SSH_PORT=${CURRENT_SSH_PORT:-22}
log "当前 SSH 端口: $CURRENT_SSH_PORT"

apt-get install -y nftables 2>/dev/null || { error "nftables 安装失败"; return 0; }

backup_file /etc/nftables.conf

cat > /etc/nftables.conf << NFTEOF
#!/usr/sbin/nft -f
flush ruleset

table inet firewall {

    set allowed_tcp_ports {
        type inet_service
        elements = { ${CURRENT_SSH_PORT}, 80, 443, 8888 }
    }

    set blacklist_v4 {
        type ipv4_addr; flags timeout; timeout 24h
    }
    set blacklist_v6 {
        type ipv6_addr; flags timeout; timeout 24h
    }
    set ssh_bruteforce_v4 {
        type ipv4_addr; flags dynamic,timeout; timeout 15m
    }

    chain input {
        type filter hook input priority filter; policy drop;

        iif "lo" accept
        ct state established,related accept
        ct state invalid drop

        ip saddr @blacklist_v4 drop
        ip6 saddr @blacklist_v6 drop

        # ICMP
        ip protocol icmp icmp type { echo-request, echo-reply, destination-unreachable, time-exceeded, parameter-problem } limit rate 10/second accept
        ip6 nexthdr icmpv6 icmpv6 type { echo-request, echo-reply, destination-unreachable, packet-too-big, time-exceeded, parameter-problem, nd-router-solicit, nd-router-advert, nd-neighbor-solicit, nd-neighbor-advert } limit rate 10/second accept

        # 端口扫描: 无效标志
        tcp flags & (fin|syn) == fin|syn drop
        tcp flags & (syn|rst) == syn|rst drop
        tcp flags & (fin|syn|rst|psh|ack|urg) == 0x0 drop
        tcp flags & (fin|syn|rst|psh|ack|urg) == fin|psh|urg drop
        tcp flags & (fin|syn|rst|psh|ack|urg) == fin|syn|rst|psh|ack|urg drop

        # Docker 桥接
        iifname "docker0" accept
        iifname "br-*" accept

        # SSH 防暴力 (在端口放行之前)
        tcp dport ${CURRENT_SSH_PORT} ct state new add @ssh_bruteforce_v4 { ip saddr limit rate 4/minute burst 6 } accept
        tcp dport ${CURRENT_SSH_PORT} ct state new drop

        # 允许指定端口 (新连接)
        tcp dport @allowed_tcp_ports ct state new accept

        # 修正: SYN Flood 保护 → 仅限速丢弃, 不 accept
        # 即到这里的都是未匹配端口的SYN, 直接丢弃
        # 高速SYN攻击的全局防护由 syncookies 内核参数处理

        # 日志 (限速)
        limit rate 5/minute burst 10 packets log prefix "[NFT-DROP] " level warn
        counter drop
    }

    chain forward {
        type filter hook forward priority filter; policy accept;
        ct state established,related accept
        iifname "docker0" accept
        oifname "docker0" accept
        iifname "br-*" accept
        oifname "br-*" accept
        ct state invalid drop
    }

    chain output {
        type filter hook output priority filter; policy accept;
    }
}
NFTEOF

if nft -c -f /etc/nftables.conf 2>&1; then
    nft -f /etc/nftables.conf
    systemctl enable nftables 2>/dev/null || true
    log "nftables 已加载"
else
    error "nftables 规则验证失败, 保留原配置"
fi

# fw 管理工具
cat > /usr/local/bin/fw << 'FWEOF'
#!/bin/bash
case "$1" in
    status)  nft list ruleset ;;
    ports)   nft list set inet firewall allowed_tcp_ports ;;
    add-port) [[ -z "$2" ]] && echo "用法: fw add-port <端口>" && exit 1
              nft add element inet firewall allowed_tcp_ports { "$2" }; echo "已添加: $2" ;;
    del-port) [[ -z "$2" ]] && echo "用法: fw del-port <端口>" && exit 1
              nft delete element inet firewall allowed_tcp_ports { "$2" }; echo "已删除: $2" ;;
    ban)     [[ -z "$2" ]] && echo "用法: fw ban <IP> [时间]" && exit 1
             nft add element inet firewall blacklist_v4 { "$2" timeout "${3:-24h}" }; echo "已封禁: $2" ;;
    unban)   [[ -z "$2" ]] && echo "用法: fw unban <IP>" && exit 1
             nft delete element inet firewall blacklist_v4 { "$2" }; echo "已解封: $2" ;;
    banned)  echo "=== IPv4 ==="; nft list set inet firewall blacklist_v4
             echo "=== IPv6 ==="; nft list set inet firewall blacklist_v6 ;;
    save)    nft list ruleset > /etc/nftables.conf; echo "已保存" ;;
    reload)  nft -f /etc/nftables.conf; echo "已重载" ;;
    *)       echo "用法: fw {status|ports|add-port|del-port|ban|unban|banned|save|reload}" ;;
esac
FWEOF
chmod +x /usr/local/bin/fw

log "✅ 防火墙配置完成 (使用 'fw' 命令管理)"
