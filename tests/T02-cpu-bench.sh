#!/usr/bin/env bash
############################################################################
# tests/T02-cpu-bench.sh - CPU 多维基准测试
############################################################################

header "🧮 T02: CPU 基准测试"

CPU_CORES=$(nproc)
{

echo -e "${CYAN}━━━ 测试环境 ━━━${NC}"
echo "  CPU: $(grep 'model name' /proc/cpuinfo | head -1 | cut -d':' -f2 | xargs)"
echo "  核心/线程: $CPU_CORES"
echo ""

#--- 1. sysbench CPU 测试 ---#
if command -v sysbench &>/dev/null; then
    echo -e "${CYAN}━━━ Sysbench CPU 测试 ━━━${NC}"

    echo -e "\n  ${WHITE}[单线程]${NC}"
    sysbench cpu --cpu-max-prime=20000 --threads=1 --time=15 run 2>/dev/null | \
        grep -E "events per second|total time|total number of events|min:|avg:|max:|95th"

    echo -e "\n  ${WHITE}[多线程 (${CPU_CORES} 线程)]${NC}"
    sysbench cpu --cpu-max-prime=20000 --threads=$CPU_CORES --time=15 run 2>/dev/null | \
        grep -E "events per second|total time|total number of events|min:|avg:|max:|95th"

    echo -e "\n  ${WHITE}[高精度计算 单线程]${NC}"
    sysbench cpu --cpu-max-prime=100000 --threads=1 --time=30 run 2>/dev/null | \
        grep -E "events per second|total time"

else
    warn "sysbench 未安装，使用内置测试"
fi

#--- 2. 内置 SHA256 哈希性能 ---#
echo -e "\n${CYAN}━━━ SHA256 哈希性能 ━━━${NC}"
if command -v openssl &>/dev/null; then
    echo -e "  ${WHITE}[AES-256-CBC]${NC}"
    openssl speed -evp aes-256-cbc 2>/dev/null | tail -1

    echo -e "  ${WHITE}[SHA256]${NC}"
    openssl speed -evp sha256 2>/dev/null | tail -1

    echo -e "  ${WHITE}[ChaCha20-Poly1305]${NC}"
    openssl speed -evp chacha20-poly1305 2>/dev/null | tail -1
fi

#--- 3. 内置圆周率计算性能 ---#
echo -e "\n${CYAN}━━━ 圆周率计算 (bc) ━━━${NC}"
if command -v bc &>/dev/null; then
    local pi_start=$(date +%s%N)
    echo "scale=5000; 4*a(1)" | bc -l > /dev/null 2>&1
    local pi_end=$(date +%s%N)
    local pi_ms=$(( (pi_end - pi_start) / 1000000 ))
    echo "  计算 5000 位圆周率: ${pi_ms}ms"

    # 评级
    if [[ $pi_ms -lt 1000 ]]; then
        echo -e "  评级: ${GREEN}★★★★★ 极速${NC}"
    elif [[ $pi_ms -lt 3000 ]]; then
        echo -e "  评级: ${GREEN}★★★★☆ 优秀${NC}"
    elif [[ $pi_ms -lt 6000 ]]; then
        echo -e "  评级: ${YELLOW}★★★☆☆ 良好${NC}"
    elif [[ $pi_ms -lt 12000 ]]; then
        echo -e "  评级: ${YELLOW}★★☆☆☆ 一般${NC}"
    else
        echo -e "  评级: ${RED}★☆☆☆☆ 较慢${NC}"
    fi
fi

#--- 4. dd + md5sum 综合 CPU+IO ---#
echo -e "\n${CYAN}━━━ 压缩性能测试 ━━━${NC}"
local comp_file="/tmp/cpu_bench_$$"
dd if=/dev/urandom of="$comp_file" bs=1M count=64 2>/dev/null

if command -v gzip &>/dev/null; then
    local gz_start=$(date +%s%N)
    gzip -c -9 "$comp_file" > /dev/null
    local gz_end=$(date +%s%N)
    echo "  gzip -9 压缩 64MB: $(( (gz_end - gz_start) / 1000000 ))ms"
fi

if command -v xz &>/dev/null; then
    local xz_start=$(date +%s%N)
    xz -c -1 "$comp_file" > /dev/null 2>&1
    local xz_end=$(date +%s%N)
    echo "  xz -1 压缩 64MB: $(( (xz_end - xz_start) / 1000000 ))ms"
fi

rm -f "$comp_file"

} 2>&1 | tee -a "$LOG_FILE" "$REPORT_FILE"

log "✅ T02 CPU 基准测试完成"
