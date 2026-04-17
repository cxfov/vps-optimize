#!/usr/bin/env bash
############################################################################
# tests/T08-full-bench.sh - 综合跑分 (YABS / Bench.sh / UnixBench)
############################################################################

header "🏆 T08: 综合跑分测试"

{

echo -e "${CYAN}可选的跑分工具:${NC}"
echo -e "  ${WHITE}[1]${NC} YABS (Yet-Another-Bench-Script) - 推荐，约5-15分钟"
echo -e "  ${WHITE}[2]${NC} Bench.sh (秋水逸冰) - 快速综合，约3分钟"
echo -e "  ${WHITE}[3]${NC} LemonBench - 综合测试，约10分钟"
echo -e "  ${WHITE}[4]${NC} UnixBench - 传统跑分，约30分钟"
echo -e "  ${WHITE}[5]${NC} Geekbench 6 - 专业CPU跑分，约5-10分钟"
echo -e "  ${WHITE}[A]${NC} 全部运行"
echo -e "  ${WHITE}[S]${NC} 跳过"
echo ""
read -rp "  选择 [1-5/A/S]: " bench_choice

run_yabs() {
    echo -e "\n${CYAN}━━━ YABS (Yet-Another-Bench-Script) ━━━${NC}"
    curl -sL yabs.sh | bash -s -- -i -5
}

run_bench_sh() {
    echo -e "\n${CYAN}━━━ Bench.sh ━━━${NC}"
    curl -sL bench.sh | bash
}

run_lemonbench() {
    echo -e "\n${CYAN}━━━ LemonBench ━━━${NC}"
    curl -sL https://raw.githubusercontent.com/LemonBench/LemonBench/main/LemonBench.sh | bash -s -- --fast
}

run_unixbench() {
    echo -e "\n${CYAN}━━━ UnixBench ━━━${NC}"
    warn "UnixBench 耗时较长 (20-40分钟)"
    if [[ ! -d "$TOOL_DIR/UnixBench" ]]; then
        cd "$TOOL_DIR"
        curl -sL "https://github.com/kdlucas/byte-unixbench/archive/refs/heads/master.tar.gz" | tar xz
        mv byte-unixbench-master/UnixBench . 2>/dev/null
        cd UnixBench && make 2>/dev/null
    fi
    if [[ -f "$TOOL_DIR/UnixBench/Run" ]]; then
        cd "$TOOL_DIR/UnixBench" && ./Run -i 1 2>&1 | tee -a "$REPORT_FILE"
        cd "$SCRIPT_DIR"
    else
        warn "UnixBench 编译失败"
    fi
}

run_geekbench() {
    echo -e "\n${CYAN}━━━ Geekbench 6 ━━━${NC}"
    if [[ ! -f "$TOOL_DIR/geekbench6" ]]; then
        local arch=$(uname -m)
        local gb_url=""
        case "$arch" in
            x86_64)  gb_url="https://cdn.geekbench.com/Geekbench-6.3.0-Linux.tar.gz" ;;
            aarch64) gb_url="https://cdn.geekbench.com/Geekbench-6.3.0-LinuxARMPreview.tar.gz" ;;
        esac
        if [[ -n "$gb_url" ]]; then
            curl -sL "$gb_url" | tar xz -C "$TOOL_DIR/" 2>/dev/null
            ln -sf "$TOOL_DIR"/Geekbench-6*/geekbench6 "$TOOL_DIR/geekbench6" 2>/dev/null
        fi
    fi
    if [[ -x "$TOOL_DIR/geekbench6" ]]; then
        "$TOOL_DIR/geekbench6" 2>&1 | tee -a "$REPORT_FILE"
    else
        warn "Geekbench 下载/安装失败, 可手动执行"
        info "curl -sL https://cdn.geekbench.com/Geekbench-6.3.0-Linux.tar.gz | tar xz && cd Geekbench-6* && ./geekbench6"
    fi
}

case "${bench_choice,,}" in
    1) run_yabs ;;
    2) run_bench_sh ;;
    3) run_lemonbench ;;
    4) run_unixbench ;;
    5) run_geekbench ;;
    a) run_yabs; run_bench_sh; run_lemonbench ;;
    s|*) info "跳过综合跑分" ;;
esac

} 2>&1 | tee -a "$LOG_FILE"

log "✅ T08 综合跑分完成"
