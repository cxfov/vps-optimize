#!/usr/bin/env bash
############################################################################
# modules/03-bbr.sh - BBR 拥塞控制 (修正: 不使用return退出)
############################################################################

header "模块 03: BBR 拥塞控制"

KERNEL_VERSION=$(uname -r | cut -d'-' -f1)
KERNEL_MAJOR=$(echo "$KERNEL_VERSION" | cut -d'.' -f1)
KERNEL_MINOR=$(echo "$KERNEL_VERSION" | cut -d'.' -f2)

log "当前内核版本: $(uname -r)"

if [[ $KERNEL_MAJOR -lt 4 ]] || { [[ $KERNEL_MAJOR -eq 4 ]] && [[ $KERNEL_MINOR -lt 9 ]]; }; then
    error "内核版本过低(需4.9+, 当前$KERNEL_VERSION), 跳过 BBR"
    # 不 return 1, 让脚本继续
else

    modprobe tcp_bbr 2>/dev/null || warn "tcp_bbr 模块加载失败(可能已内建)"

    if ! grep -q "tcp_bbr" /etc/modules-load.d/*.conf 2>/dev/null; then
        echo "tcp_bbr" > /etc/modules-load.d/tcp_bbr.conf
    fi

    cat > /etc/sysctl.d/50-bbr.conf << 'EOF'
net.core.default_qdisc = fq
net.ipv4.tcp_congestion_control = bbr
net.ipv4.tcp_ecn = 2
EOF

    sysctl --system 2>&1 | grep -E "bbr|qdisc" || true

    log "BBR 验证:"
    echo -e "  拥塞算法: $(sysctl -n net.ipv4.tcp_congestion_control 2>/dev/null)"
    echo -e "  队列规则: $(sysctl -n net.core.default_qdisc 2>/dev/null)"

    if [[ "$(sysctl -n net.ipv4.tcp_congestion_control 2>/dev/null)" == "bbr" ]]; then
        log "✅ BBR 已启用"
    else
        warn "BBR 将在重启后生效"
    fi

    # 网卡队列优化
    for iface in $(ls /sys/class/net/ 2>/dev/null | grep -v lo); do
        ip link set "$iface" txqueuelen 10000 2>/dev/null || true
        if command -v ethtool &>/dev/null; then
            ethtool -K "$iface" gro on gso on tso on 2>/dev/null || true
        fi
    done
fi

log "✅ BBR 模块完成"
