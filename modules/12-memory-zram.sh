#!/usr/bin/env bash
############################################################################
# modules/12-memory-zram.sh - 内存/ZRAM/Swap (修正版)
# 修复: setup-zram.sh 压缩算法回退逻辑错误
############################################################################

header "模块 12: 内存 / ZRAM / Swap 深度优化"

TOTAL_MEM_KB=$(grep MemTotal /proc/meminfo | awk '{print $2}')
TOTAL_MEM_MB=$((TOTAL_MEM_KB / 1024))

log "系统内存: ${TOTAL_MEM_MB}MB"

#===========================================================================
# 1. ZRAM 配置
#===========================================================================
log "配置 ZRAM 压缩内存..."

if lsmod | grep -q zram; then
    for zram_dev in /dev/zram*; do
        swapoff "$zram_dev" 2>/dev/null
    done
    rmmod zram 2>/dev/null || true
fi

modprobe zram num_devices=1 2>/dev/null

if [[ -b /dev/zram0 ]]; then
    if [[ $TOTAL_MEM_MB -le 2048 ]]; then
        ZRAM_SIZE_MB=$(( TOTAL_MEM_MB / 2 ))
    elif [[ $TOTAL_MEM_MB -le 4096 ]]; then
        ZRAM_SIZE_MB=$(( TOTAL_MEM_MB * 3 / 10 ))
    else
        ZRAM_SIZE_MB=$(( TOTAL_MEM_MB / 4 ))
    fi
    [[ $ZRAM_SIZE_MB -gt 4096 ]] && ZRAM_SIZE_MB=4096

    local comp_algo="lzo"
    if grep -q lz4 /sys/block/zram0/comp_algorithm 2>/dev/null; then
        comp_algo="lz4"
    fi
    if grep -q zstd /sys/block/zram0/comp_algorithm 2>/dev/null; then
        comp_algo="zstd"
    fi

    echo "$comp_algo" > /sys/block/zram0/comp_algorithm 2>/dev/null
    echo "${ZRAM_SIZE_MB}M" > /sys/block/zram0/disksize 2>/dev/null
    mkswap /dev/zram0 2>/dev/null
    swapon -p 100 /dev/zram0 2>/dev/null

    log "  ZRAM: ${ZRAM_SIZE_MB}MB, 算法: $comp_algo, 优先级: 100"
else
    warn "ZRAM 设备创建失败"
fi

#--- 修正: setup-zram.sh 算法回退逻辑 ---#
cat > /usr/local/bin/setup-zram.sh << 'ZRAMEOF'
#!/bin/bash
# ZRAM 配置脚本 - 开机自动执行
modprobe zram num_devices=1 2>/dev/null
sleep 1
[ ! -b /dev/zram0 ] && exit 0

TOTAL_MEM=$(grep MemTotal /proc/meminfo | awk '{print $2}')
TOTAL_MB=$((TOTAL_MEM / 1024))

if [ "$TOTAL_MB" -le 2048 ]; then
    SIZE=$((TOTAL_MB / 2))
elif [ "$TOTAL_MB" -le 4096 ]; then
    SIZE=$((TOTAL_MB * 3 / 10))
else
    SIZE=$((TOTAL_MB / 4))
fi
[ "$SIZE" -gt 4096 ] && SIZE=4096

# 修正: 从低到高选择, 最后可用的胜出
ALGO="lzo"
grep -q lz4 /sys/block/zram0/comp_algorithm 2>/dev/null && ALGO="lz4"
grep -q zstd /sys/block/zram0/comp_algorithm 2>/dev/null && ALGO="zstd"

echo "$ALGO" > /sys/block/zram0/comp_algorithm
echo "${SIZE}M" > /sys/block/zram0/disksize
mkswap /dev/zram0
swapon -p 100 /dev/zram0
ZRAMEOF
chmod +x /usr/local/bin/setup-zram.sh

cat > /etc/systemd/system/zram.service << 'EOF'
[Unit]
Description=Setup ZRAM compressed swap
After=local-fs.target

[Service]
Type=oneshot
ExecStart=/usr/local/bin/setup-zram.sh
ExecStop=/bin/bash -c 'swapoff /dev/zram0 2>/dev/null; rmmod zram 2>/dev/null'
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable zram.service

#===========================================================================
# 2-5 保持原结构，略有整理
#===========================================================================
log "优化传统 Swap..."
if [[ $(swapon -s | wc -l) -le 1 ]] && [[ ! -b /dev/zram0 ]]; then
    log "  未检测到 Swap, 创建 swap 文件..."
    local SWAP_SIZE="2G"
    [[ $TOTAL_MEM_MB -le 1024 ]] && SWAP_SIZE="1G"

    if [[ ! -f /swapfile ]]; then
        fallocate -l "$SWAP_SIZE" /swapfile 2>/dev/null || \
            dd if=/dev/zero of=/swapfile bs=1M count="${SWAP_SIZE%G}000" 2>/dev/null
        chmod 600 /swapfile
        mkswap /swapfile
        swapon /swapfile
        grep -q "/swapfile" /etc/fstab || echo "/swapfile none swap sw,pri=10 0 0" >> /etc/fstab
        log "  Swap 文件已创建: $SWAP_SIZE"
    fi
fi

log "优化内存管理参数..."

# 判断 swappiness
local swap_val=5
[[ -b /dev/zram0 ]] && swap_val=30

cat > /etc/sysctl.d/95-memory.conf << EOF
vm.swappiness = ${swap_val}
vm.vfs_cache_pressure = 50
vm.overcommit_memory = 1
vm.overcommit_ratio = 80
vm.max_map_count = 1048576
vm.min_free_kbytes = $(( TOTAL_MEM_KB / 100 < 65536 ? 65536 : TOTAL_MEM_KB / 100 ))
vm.nr_hugepages = 0
vm.watermark_scale_factor = 200
vm.watermark_boost_factor = 0
vm.compaction_proactiveness = 20
vm.compact_unevictable_allowed = 1
vm.zone_reclaim_mode = 0
vm.panic_on_oom = 0
vm.oom_kill_allocating_task = 1
vm.oom_dump_tasks = 1
EOF

sysctl --system 2>&1 | tail -3

log "配置透明大页策略..."
echo "madvise" > /sys/kernel/mm/transparent_hugepage/enabled 2>/dev/null
echo "defer+madvise" > /sys/kernel/mm/transparent_hugepage/defrag 2>/dev/null

cat > /etc/tmpfiles.d/thp.conf << 'EOF'
w /sys/kernel/mm/transparent_hugepage/enabled - - - - madvise
w /sys/kernel/mm/transparent_hugepage/defrag - - - - defer+madvise
EOF

echo ""
log "当前内存/Swap 状态:"
free -h
swapon --show 2>/dev/null | head -5

log "✅ 内存/ZRAM/Swap 优化完成"
