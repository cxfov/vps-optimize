#!/usr/bin/env bash
############################################################################
# tests/T03-memory-bench.sh - 内存读写基准测试 (修正版)
# 修复: 延迟计算 / 1000 应为每操作延迟
############################################################################

header "🧠 T03: 内存读写基准测试"

{

echo -e "${CYAN}━━━ 系统内存信息 ━━━${NC}"
free -h
echo ""

if command -v sysbench &>/dev/null; then
    echo -e "${CYAN}━━━ Sysbench 内存测试 ━━━${NC}"

    echo -e "\n  ${WHITE}[顺序写入 - 单线程]${NC}"
    sysbench memory --memory-block-size=1M --memory-total-size=8G \
        --memory-oper=write --memory-access-mode=seq \
        --threads=1 run 2>/dev/null | grep -E "transferred|total time|Operations"

    echo -e "\n  ${WHITE}[顺序读取 - 单线程]${NC}"
    sysbench memory --memory-block-size=1M --memory-total-size=8G \
        --memory-oper=read --memory-access-mode=seq \
        --threads=1 run 2>/dev/null | grep -E "transferred|total time|Operations"

    echo -e "\n  ${WHITE}[随机写入 - 多线程]${NC}"
    sysbench memory --memory-block-size=4K --memory-total-size=4G \
        --memory-oper=write --memory-access-mode=rnd \
        --threads=$(nproc) run 2>/dev/null | grep -E "transferred|total time|Operations"

    echo -e "\n  ${WHITE}[随机读取 - 多线程]${NC}"
    sysbench memory --memory-block-size=4K --memory-total-size=4G \
        --memory-oper=read --memory-access-mode=rnd \
        --threads=$(nproc) run 2>/dev/null | grep -E "transferred|total time|Operations"
fi

echo -e "\n${CYAN}━━━ dd 内存带宽测试 ━━━${NC}"
echo -e "  ${WHITE}[/dev/zero -> /dev/null 1GB]${NC}"
dd if=/dev/zero of=/dev/null bs=1M count=1024 2>&1 | tail -1

echo -e "  ${WHITE}[挂载 tmpfs 测试]${NC}"
local tmpfs_dir="/tmp/mem_bench_$$"
mkdir -p "$tmpfs_dir"
mount -t tmpfs -o size=512M tmpfs "$tmpfs_dir" 2>/dev/null || true

if mountpoint -q "$tmpfs_dir" 2>/dev/null; then
    echo -n "  写入 tmpfs 512MB: "
    dd if=/dev/zero of="$tmpfs_dir/test" bs=1M count=512 conv=fdatasync 2>&1 | tail -1
    echo -n "  读取 tmpfs 512MB: "
    dd if="$tmpfs_dir/test" of=/dev/null bs=1M 2>&1 | tail -1
    rm -f "$tmpfs_dir/test"
    umount "$tmpfs_dir"
fi
rmdir "$tmpfs_dir" 2>/dev/null

echo -e "\n${CYAN}━━━ 内存延迟估算 ━━━${NC}"

local lat_start lat_end total_ms per_op_us i
lat_start=$(date +%s%N)
for i in $(seq 1 1000); do
    dd if=/dev/urandom bs=4096 count=1 2>/dev/null | md5sum > /dev/null 2>&1
done
lat_end=$(date +%s%N)
# 修正: 总时间纳秒 -> 总毫秒, 以及每次操作微秒
total_ms=$(( (lat_end - lat_start) / 1000000 ))
per_op_us=$(( (lat_end - lat_start) / 1000 / 1000 ))   # 纳秒/1000次/1000 = 微秒/次
echo "  1000 次 4K 随机读+哈希: ${total_ms}ms"
echo "  平均每次: ${per_op_us}μs"

} 2>&1 | tee -a "$LOG_FILE" "$REPORT_FILE"

log "✅ T03 内存基准测试完成"
