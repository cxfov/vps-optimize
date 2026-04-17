#!/usr/bin/env bash
############################################################################
# modules/13-cpu-scheduler.sh - CPU 调度 (v3.2 修正)
# 修复: TOTAL_MEM_KB 在独立运行时未定义
############################################################################

header "模块 13: CPU 调度 & 频率优化"

CPU_CORES=$(nproc)

# 修正: 确保 TOTAL_MEM_KB 有定义
TOTAL_MEM_KB=${TOTAL_MEM_KB:-$(grep MemTotal /proc/meminfo | awk '{print $2}')}

#--- 1. CPU 频率 ---#
if [[ -d /sys/devices/system/cpu/cpu0/cpufreq ]]; then
    local current_governor available target_governor
    current_governor=$(cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor 2>/dev/null || echo "unknown")
    available=$(cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_available_governors 2>/dev/null || echo "")

    log "调频器: 当前=$current_governor 可用=$available"

    target_governor="performance"
    echo "$available" | grep -q "performance" || target_governor="schedutil"
    echo "$available" | grep -q "schedutil" || target_governor="ondemand"

    for cpu in /sys/devices/system/cpu/cpu*/cpufreq/scaling_governor; do
        echo "$target_governor" > "$cpu" 2>/dev/null || true
    done
    log "  已设置: $target_governor"

    cat > /etc/tmpfiles.d/cpu-governor.conf << GOVEOF
w /sys/devices/system/cpu/cpu*/cpufreq/scaling_governor - - - - $target_governor
GOVEOF
else
    info "CPU 频率调节不可用 (VPS虚拟化限制, 正常)"
fi

#--- 2. 进程调度器 ---#
log "优化调度器参数..."

local kernel_major kernel_minor
kernel_major=$(uname -r | cut -d. -f1)
kernel_minor=$(uname -r | cut -d. -f2)

local max_threads=$(( TOTAL_MEM_KB / 64 ))
[[ $max_threads -gt 4194304 ]] && max_threads=4194304
[[ $max_threads -lt 32768 ]] && max_threads=32768

{
    echo "# CPU 调度器优化 — $(date)"

    if [[ "$kernel_major" -lt 6 ]] || { [[ "$kernel_major" -eq 6 ]] && [[ "$kernel_minor" -lt 6 ]]; }; then
        echo "kernel.sched_min_granularity_ns = 3000000"
        echo "kernel.sched_wakeup_granularity_ns = 4000000"
        echo "kernel.sched_latency_ns = 12000000"
        echo "kernel.sched_migration_cost_ns = 5000000"
    else
        # EEVDF 调度器: sched_*_ns 已移除
        sysctl -n kernel.sched_migration_cost_ns &>/dev/null && \
            echo "kernel.sched_migration_cost_ns = 5000000"
    fi

    echo "kernel.sched_autogroup_enabled = 0"
    echo "kernel.sched_child_runs_first = 0"
    echo "kernel.pid_max = 4194304"
    echo "kernel.threads-max = ${max_threads}"
    echo "kernel.numa_balancing = 1"
} > /etc/sysctl.d/94-scheduler.conf

sysctl --system 2>&1 | tail -3 || true

#--- 3. IRQ ---#
if ! command -v irqbalance &>/dev/null; then
    apt-get install -y -qq irqbalance 2>/dev/null || true
fi
if command -v irqbalance &>/dev/null; then
    cat > /etc/default/irqbalance << 'EOF'
IRQBALANCE_ONESHOT=0
IRQBALANCE_ARGS="--hintpolicy=exact"
EOF
    systemctl enable irqbalance 2>/dev/null || true
    systemctl restart irqbalance 2>/dev/null || true
fi

#--- 4. C-State ---#
for cpu_state_dir in /sys/devices/system/cpu/cpu*/cpuidle/state*; do
    [[ ! -d "$cpu_state_dir" ]] && continue
    local state_idx
    state_idx=$(basename "$cpu_state_dir" | sed 's/state//')
    [[ "$state_idx" -gt 2 ]] && echo 1 > "$cpu_state_dir/disable" 2>/dev/null || true
done

log "✅ CPU 调度优化完成"
