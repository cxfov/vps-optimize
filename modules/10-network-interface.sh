#!/usr/bin/env bash
############################################################################
# modules/10-network-interface.sh - 网卡 + RPS/RFS (修正版)
# 修复: 生成的 setup-rps-rfs.sh 中不能使用 local 关键字
############################################################################

header "模块 10: 网卡 & 中断亲和 深度优化"

CPU_CORES=$(nproc)

#===========================================================================
# 1. 网卡参数优化
#===========================================================================
log "优化网卡参数..."

for iface in $(ls /sys/class/net/ | grep -v lo); do
    if [[ ! -d "/sys/class/net/$iface/device" ]] && \
       [[ ! "$iface" =~ ^(eth|ens|enp|eno) ]]; then
        continue
    fi

    log "  优化网卡: $iface"
    ip link set "$iface" txqueuelen 10000 2>/dev/null

    if command -v ethtool &>/dev/null; then
        ethtool -K "$iface" rx-checksumming on 2>/dev/null || true
        ethtool -K "$iface" tx-checksumming on 2>/dev/null || true
        ethtool -K "$iface" gro on 2>/dev/null || true
        ethtool -K "$iface" gso on 2>/dev/null || true
        ethtool -K "$iface" tso on 2>/dev/null || true
        ethtool -K "$iface" sg on 2>/dev/null || true

        ethtool -G "$iface" rx 4096 tx 4096 2>/dev/null || \
        ethtool -G "$iface" rx 1024 tx 1024 2>/dev/null || \
        ethtool -G "$iface" rx 512 tx 512 2>/dev/null || true

        ethtool -C "$iface" adaptive-rx on adaptive-tx on 2>/dev/null || true
        log "    卸载特性: $(ethtool -k "$iface" 2>/dev/null | grep -cE ': on') 项已启用"
    fi
done

#===========================================================================
# 2. RPS/RFS 配置
#===========================================================================
log "配置 RPS/RFS..."

calc_cpu_mask() {
    local cores=$1
    if [[ $cores -le 32 ]]; then
        printf "%x" $(( (1 << cores) - 1 ))
    else
        printf "%x" $(( (1 << 32) - 1 ))
    fi
}

RPS_MASK=$(calc_cpu_mask "$CPU_CORES")
RFS_ENTRIES=$(( 32768 * CPU_CORES ))
[[ $RFS_ENTRIES -gt 524288 ]] && RFS_ENTRIES=524288

echo "$RFS_ENTRIES" > /proc/sys/net/core/rps_sock_flow_entries 2>/dev/null
log "  全局 RFS 表: $RFS_ENTRIES 条目"

for iface in $(ls /sys/class/net/ | grep -v lo); do
    local rx_queues_dir="/sys/class/net/$iface/queues"
    [[ ! -d "$rx_queues_dir" ]] && continue

    local per_queue_entries=0
    local rx_count
    rx_count=$(ls -d "$rx_queues_dir"/rx-* 2>/dev/null | wc -l)
    [[ $rx_count -gt 0 ]] && per_queue_entries=$(( RFS_ENTRIES / rx_count ))

    for rx_queue in "$rx_queues_dir"/rx-*; do
        [[ -d "$rx_queue" ]] || continue
        echo "$RPS_MASK" > "$rx_queue/rps_cpus" 2>/dev/null
        echo "$per_queue_entries" > "$rx_queue/rps_flow_cnt" 2>/dev/null
    done

    local idx=0
    for tx_queue in "$rx_queues_dir"/tx-*; do
        [[ -d "$tx_queue" ]] || continue
        local cpu_idx=$(( idx % CPU_CORES ))
        printf "%x" $(( 1 << cpu_idx )) > "$tx_queue/xps_cpus" 2>/dev/null
        ((idx++))
    done

    log "  $iface: RPS=$RPS_MASK, RFS=${per_queue_entries}/队列"
done

#===========================================================================
# 3. 持久化 (修正: 不使用 local)
#===========================================================================
log "创建 RPS/RFS 持久化服务..."

# 修正: 生成的脚本作为独立进程运行, 不能使用 local
cat > /usr/local/bin/setup-rps-rfs.sh << 'RPSEOF'
#!/bin/bash
# RPS/RFS/XPS 设置脚本 - 由 systemd 独立执行
CPU_CORES=$(nproc)

# 计算 CPU 掩码
if [ "$CPU_CORES" -le 32 ]; then
    RPS_MASK=$(printf "%x" $(( (1 << CPU_CORES) - 1 )))
else
    RPS_MASK=$(printf "%x" $(( (1 << 32) - 1 )))
fi

RFS_ENTRIES=$(( 32768 * CPU_CORES ))
[ "$RFS_ENTRIES" -gt 524288 ] && RFS_ENTRIES=524288

echo "$RFS_ENTRIES" > /proc/sys/net/core/rps_sock_flow_entries 2>/dev/null

for iface in $(ls /sys/class/net/ | grep -v lo); do
    rx_count=$(ls -d /sys/class/net/"$iface"/queues/rx-* 2>/dev/null | wc -l)
    [ "$rx_count" -eq 0 ] && continue
    per_queue=$(( RFS_ENTRIES / rx_count ))

    for rx_queue in /sys/class/net/"$iface"/queues/rx-*; do
        [ -d "$rx_queue" ] || continue
        echo "$RPS_MASK" > "$rx_queue/rps_cpus" 2>/dev/null
        echo "$per_queue" > "$rx_queue/rps_flow_cnt" 2>/dev/null
    done

    ip link set "$iface" txqueuelen 10000 2>/dev/null
done
RPSEOF
chmod +x /usr/local/bin/setup-rps-rfs.sh

cat > /etc/systemd/system/rps-rfs.service << 'EOF'
[Unit]
Description=Setup RPS/RFS/XPS network optimization
After=network-online.target

[Service]
Type=oneshot
ExecStart=/usr/local/bin/setup-rps-rfs.sh
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable rps-rfs.service

#===========================================================================
# 4. 补充内核参数
#===========================================================================
log "补充网络栈内核参数..."

cat > /etc/sysctl.d/96-network-advanced.conf << 'EOF'
net.core.netdev_budget = 1200
net.core.netdev_budget_usecs = 20000
net.core.bpf_jit_enable = 1
net.core.bpf_jit_harden = 0

net.ipv4.neigh.default.gc_thresh1 = 2048
net.ipv4.neigh.default.gc_thresh2 = 8192
net.ipv4.neigh.default.gc_thresh3 = 16384
net.ipv4.neigh.default.gc_stale_time = 120

net.ipv6.neigh.default.gc_thresh1 = 1024
net.ipv6.neigh.default.gc_thresh2 = 4096
net.ipv6.neigh.default.gc_thresh3 = 8192

net.ipv4.route.gc_timeout = 100
net.core.dev_weight = 64
EOF

sysctl --system 2>&1 | tail -3

log "✅ 网卡与中断亲和优化完成"
