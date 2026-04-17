#!/usr/bin/env bash
############################################################################
# tests/T04-disk-bench.sh - 磁盘 I/O 全面测试 (修正版)
############################################################################

header "💾 T04: 磁盘 I/O 性能测试"

TEST_DIR="/tmp/disk_bench_$$"
mkdir -p "$TEST_DIR"

{

echo -e "${CYAN}━━━ 磁盘设备信息 ━━━${NC}"
local dev rota sched devsize
for dev in $(lsblk -d -n -o NAME | grep -E '^(sd|vd|nvme|xvd)'); do
    rota=$(cat /sys/block/"$dev"/queue/rotational 2>/dev/null)
    sched=$(cat /sys/block/"$dev"/queue/scheduler 2>/dev/null)
    devsize=$(lsblk -d -n -o SIZE "/dev/$dev" 2>/dev/null)
    local dtype="HDD"
    [[ "$rota" == "0" ]] && dtype="SSD/NVMe"
    echo "  /dev/$dev: ${devsize} | 类型: $dtype | 调度器: $sched"
    if command -v hdparm &>/dev/null; then
        echo -n "  hdparm 缓冲读取: "
        hdparm -T "/dev/$dev" 2>/dev/null | grep "Timing" | awk '{print $NF, $(NF-1)}'
        echo -n "  hdparm 磁盘读取: "
        hdparm -t "/dev/$dev" 2>/dev/null | grep "Timing" | awk '{print $NF, $(NF-1)}'
    fi
done

#--- 1. dd 顺序读写 ---#
echo -e "\n${CYAN}━━━ dd 顺序读写 ━━━${NC}"

local bs bs_num
for bs in 1M 4M 16M; do
    bs_num=${bs%M}
    echo -e "\n  ${WHITE}[块大小: $bs]${NC}"
    echo -n "  顺序写 512MB: "
    dd if=/dev/zero of="$TEST_DIR/dd_test" bs="$bs" count=$((512 / bs_num)) \
        conv=fdatasync oflag=direct 2>&1 | tail -1
    echo 3 > /proc/sys/vm/drop_caches 2>/dev/null
    echo -n "  顺序读 512MB: "
    dd if="$TEST_DIR/dd_test" of=/dev/null bs="$bs" iflag=direct 2>&1 | tail -1
    rm -f "$TEST_DIR/dd_test"
done

#--- 2. fio 深度测试 ---#
if command -v fio &>/dev/null; then
    echo -e "\n${CYAN}━━━ fio 专业 I/O 测试 ━━━${NC}"

    echo -e "\n  ${WHITE}[4K 随机读 — iodepth=32 — 30s]${NC}"
    fio --name=rand_read --ioengine=libaio --rw=randread --bs=4k \
        --size=256M --numjobs=1 --iodepth=32 --runtime=30 --time_based \
        --direct=1 --directory="$TEST_DIR" --group_reporting --output-format=terse \
        2>/dev/null | awk -F';' '{
            printf "  IOPS: %s | 带宽: %.2f MB/s | 延迟avg: %s μs\n", $8, $7/1024, $16
        }'

    echo -e "\n  ${WHITE}[4K 随机写 — iodepth=32 — 30s]${NC}"
    fio --name=rand_write --ioengine=libaio --rw=randwrite --bs=4k \
        --size=256M --numjobs=1 --iodepth=32 --runtime=30 --time_based \
        --direct=1 --directory="$TEST_DIR" --group_reporting --output-format=terse \
        2>/dev/null | awk -F';' '{
            printf "  IOPS: %s | 带宽: %.2f MB/s | 延迟avg: %s μs\n", $49, $48/1024, $57
        }'

    echo -e "\n  ${WHITE}[1M 顺序读 — iodepth=8 — 30s]${NC}"
    fio --name=seq_read --ioengine=libaio --rw=read --bs=1M \
        --size=512M --numjobs=1 --iodepth=8 --runtime=30 --time_based \
        --direct=1 --directory="$TEST_DIR" --group_reporting --output-format=terse \
        2>/dev/null | awk -F';' '{
            printf "  IOPS: %s | 带宽: %.2f MB/s\n", $8, $7/1024
        }'

    echo -e "\n  ${WHITE}[1M 顺序写 — iodepth=8 — 30s]${NC}"
    fio --name=seq_write --ioengine=libaio --rw=write --bs=1M \
        --size=512M --numjobs=1 --iodepth=8 --runtime=30 --time_based \
        --direct=1 --directory="$TEST_DIR" --group_reporting --output-format=terse \
        2>/dev/null | awk -F';' '{
            printf "  IOPS: %s | 带宽: %.2f MB/s\n", $49, $48/1024
        }'

    echo -e "\n  ${WHITE}[4K 混合随机读写 70/30 — 30s]${NC}"
    fio --name=randrw --ioengine=libaio --rw=randrw --rwmixread=70 --bs=4k \
        --size=256M --numjobs=4 --iodepth=32 --runtime=30 --time_based \
        --direct=1 --directory="$TEST_DIR" --group_reporting \
        2>/dev/null | grep -E "IOPS|bw=" | head -4

    rm -f "$TEST_DIR"/rand_* "$TEST_DIR"/seq_* "$TEST_DIR"/randrw*
else
    warn "fio 未安装, 使用 dd 基础测试"
fi

#--- 3. IOPS 简易估算 ---#
echo -e "\n${CYAN}━━━ 4K IOPS 快速估算 ━━━${NC}"
sync
echo 3 > /proc/sys/vm/drop_caches 2>/dev/null
local iops_start iops_end iops_elapsed_ms est_iops
iops_start=$(date +%s%N)
dd if=/dev/zero of="$TEST_DIR/iops_test" bs=4k count=10000 oflag=dsync 2>/dev/null
iops_end=$(date +%s%N)
iops_elapsed_ms=$(( (iops_end - iops_start) / 1000000 ))
if [[ $iops_elapsed_ms -gt 0 ]]; then
    est_iops=$(( 10000 * 1000 / iops_elapsed_ms ))
else
    est_iops=0
fi
echo "  10000 次 4K dsync: ${iops_elapsed_ms}ms"
echo "  估算 IOPS: ~${est_iops}"

if [[ $est_iops -gt 50000 ]]; then
    echo -e "  评级: ${GREEN}★★★★★ NVMe 级别${NC}"
elif [[ $est_iops -gt 10000 ]]; then
    echo -e "  评级: ${GREEN}★★★★☆ 高性能 SSD${NC}"
elif [[ $est_iops -gt 3000 ]]; then
    echo -e "  评级: ${YELLOW}★★★☆☆ 标准 SSD${NC}"
elif [[ $est_iops -gt 500 ]]; then
    echo -e "  评级: ${YELLOW}★★☆☆☆ 入门 SSD/虚拟化限速${NC}"
else
    echo -e "  评级: ${RED}★☆☆☆☆ HDD 或严重限速${NC}"
fi

rm -f "$TEST_DIR/iops_test"

} 2>&1 | tee -a "$LOG_FILE" "$REPORT_FILE"

rm -rf "$TEST_DIR"
log "✅ T04 磁盘 I/O 测试完成"
