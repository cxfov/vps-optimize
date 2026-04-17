#!/usr/bin/env bash
############################################################################
# modules/09-io-disk.sh - 磁盘 I/O 调度/文件系统深度优化
############################################################################

header "模块 09: 磁盘 I/O 深度优化"

#===========================================================================
# 1. 自动检测磁盘类型并设置最优调度器
#===========================================================================
log "检测磁盘类型并优化 I/O 调度器..."

for dev in $(lsblk -d -n -o NAME | grep -E '^(sd|vd|nvme|xvd)'); do
    local rotational=$(cat /sys/block/$dev/queue/rotational 2>/dev/null)
    local current_sched=$(cat /sys/block/$dev/queue/scheduler 2>/dev/null)

    if [[ "$rotational" == "0" ]]; then
        # SSD/NVMe -> 使用 none (noop) 或 mq-deadline
        if echo "$current_sched" | grep -q "\[none\]"; then
            log "  /dev/$dev (SSD): 已使用最优调度器 [none]"
        else
            echo "none" > /sys/block/$dev/queue/scheduler 2>/dev/null && \
                log "  /dev/$dev (SSD): 设置调度器为 none" || \
                { echo "mq-deadline" > /sys/block/$dev/queue/scheduler 2>/dev/null && \
                  log "  /dev/$dev (SSD): 设置调度器为 mq-deadline"; }
        fi

        # SSD 特定优化
        echo 0 > /sys/block/$dev/queue/add_random 2>/dev/null
        echo 0 > /sys/block/$dev/queue/iostats 2>/dev/null
        echo 2 > /sys/block/$dev/queue/rq_affinity 2>/dev/null
        echo 256 > /sys/block/$dev/queue/nr_requests 2>/dev/null
    else
        # HDD -> 使用 mq-deadline 或 bfq
        echo "mq-deadline" > /sys/block/$dev/queue/scheduler 2>/dev/null && \
            log "  /dev/$dev (HDD): 设置调度器为 mq-deadline"
        echo 1 > /sys/block/$dev/queue/rq_affinity 2>/dev/null
        echo 128 > /sys/block/$dev/queue/nr_requests 2>/dev/null
    fi
done

#===========================================================================
# 2. 持久化调度器设置 (udev 规则)
#===========================================================================
log "创建 udev 规则持久化 I/O 调度器..."

cat > /etc/udev/rules.d/60-io-scheduler.rules << 'EOF'
# SSD/NVMe -> none (noop)
ACTION=="add|change", KERNEL=="sd*|vd*|nvme*|xvd*", ATTR{queue/rotational}=="0", ATTR{queue/scheduler}="none"
# HDD -> mq-deadline
ACTION=="add|change", KERNEL=="sd*|vd*|xvd*", ATTR{queue/rotational}=="1", ATTR{queue/scheduler}="mq-deadline"

# SSD 优化参数
ACTION=="add|change", KERNEL=="sd*|vd*|nvme*|xvd*", ATTR{queue/rotational}=="0", ATTR{queue/add_random}="0"
ACTION=="add|change", KERNEL=="sd*|vd*|nvme*|xvd*", ATTR{queue/rotational}=="0", ATTR{queue/rq_affinity}="2"
ACTION=="add|change", KERNEL=="sd*|vd*|nvme*|xvd*", ATTR{queue/rotational}=="0", ATTR{queue/nr_requests}="256"
EOF

udevadm control --reload-rules 2>/dev/null
udevadm trigger 2>/dev/null

#===========================================================================
# 3. Readahead 优化
#===========================================================================
log "优化预读取参数..."
for dev in $(lsblk -d -n -o NAME | grep -E '^(sd|vd|nvme|xvd)'); do
    local rotational=$(cat /sys/block/$dev/queue/rotational 2>/dev/null)
    if [[ "$rotational" == "0" ]]; then
        # SSD: 适中的 readahead
        blockdev --setra 256 /dev/$dev 2>/dev/null
        log "  /dev/$dev (SSD): readahead=256 sectors (128KB)"
    else
        # HDD: 较大的 readahead
        blockdev --setra 4096 /dev/$dev 2>/dev/null
        log "  /dev/$dev (HDD): readahead=4096 sectors (2MB)"
    fi
done

#===========================================================================
# 4. 文件系统挂载优化
#===========================================================================
log "检查文件系统挂载选项..."
backup_file /etc/fstab

# 获取根文件系统类型
ROOT_FS_TYPE=$(df -T / | awk 'NR==2{print $2}')
log "  根文件系统: $ROOT_FS_TYPE"

# 建议优化挂载选项 (不自动修改 fstab 避免启动问题)
echo ""
info "建议的 fstab 优化挂载选项:"
case "$ROOT_FS_TYPE" in
    ext4)
        echo "  /dev/xxx / ext4 defaults,noatime,nodiratime,commit=60,barrier=0,data=writeback 0 1"
        info "  可添加 noatime 减少写入:"
        # 仅安全地添加 noatime
        if ! grep -q "noatime" /etc/fstab; then
            sed -i 's/\(defaults\)/\1,noatime/' /etc/fstab 2>/dev/null && \
                log "  已添加 noatime 到 fstab" || true
        fi
        ;;
    xfs)
        echo "  /dev/xxx / xfs defaults,noatime,nodiratime,logbufs=8,logbsize=256k 0 1"
        if ! grep -q "noatime" /etc/fstab; then
            sed -i 's/\(defaults\)/\1,noatime/' /etc/fstab 2>/dev/null && \
                log "  已添加 noatime 到 fstab" || true
        fi
        ;;
    btrfs)
        echo "  /dev/xxx / btrfs defaults,noatime,compress=zstd,space_cache=v2,ssd 0 0"
        ;;
esac

# 重新挂载以应用 noatime
mount -o remount,noatime / 2>/dev/null && log "已重新挂载 / (noatime)" || true

#===========================================================================
# 5. tmpfs 优化
#===========================================================================
log "优化 tmpfs 挂载..."

# 确保 /tmp 使用 tmpfs（内存充足时）
TOTAL_MEM_MB=$(free -m | awk '/Mem:/{print $2}')
if [[ $TOTAL_MEM_MB -gt 2048 ]]; then
    if ! mount | grep -q "tmpfs on /tmp"; then
        info "建议: 可将 /tmp 挂载为 tmpfs 提升临时文件IO"
        info "  echo 'tmpfs /tmp tmpfs defaults,noatime,nosuid,nodev,size=512m 0 0' >> /etc/fstab"
    fi
fi

#===========================================================================
# 6. I/O 相关内核参数
#===========================================================================
log "设置 I/O 相关内核参数..."

cat > /etc/sysctl.d/97-io-optimize.conf << 'EOF'
# 减少脏数据写回频率 (配合SSD)
vm.dirty_background_ratio = 5
vm.dirty_ratio = 15
vm.dirty_expire_centisecs = 3000
vm.dirty_writeback_centisecs = 500

# 内核页面回收
vm.vfs_cache_pressure = 50
vm.min_free_kbytes = 65536

# 取消磁盘写入对/proc/stat的贡献
vm.stat_interval = 10

# 黑洞 overcommit 保护
vm.oom_kill_allocating_task = 1

# 内存分配碎片整理
vm.extfrag_threshold = 500
vm.compact_unevictable_allowed = 1
EOF

sysctl --system 2>&1 | tail -3

log "✅ 磁盘 I/O 优化完成"
