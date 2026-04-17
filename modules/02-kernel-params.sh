#!/usr/bin/env bash
############################################################################
# modules/02-kernel-params.sh - 内核参数深度优化
# 适用于高并发 Web 服务器 / 代理节点 / Docker 环境
############################################################################

header "模块 02: 内核参数深度优化"

backup_file /etc/sysctl.conf

# 获取系统资源信息用于动态计算
TOTAL_MEM_KB=$(grep MemTotal /proc/meminfo | awk '{print $2}')
TOTAL_MEM_MB=$((TOTAL_MEM_KB / 1024))
CPU_CORES=$(nproc)

log "系统内存: ${TOTAL_MEM_MB}MB, CPU核心: ${CPU_CORES}"

# 动态计算参数
# conntrack 表大小: 基于内存，每GB约65536
CONNTRACK_MAX=$(( (TOTAL_MEM_MB / 1024 + 1) * 65536 ))
[[ $CONNTRACK_MAX -lt 65536 ]] && CONNTRACK_MAX=65536
[[ $CONNTRACK_MAX -gt 2097152 ]] && CONNTRACK_MAX=2097152

# conntrack buckets = conntrack_max / 4
CONNTRACK_BUCKETS=$(( CONNTRACK_MAX / 4 ))

# file-max: 基于内存
FILE_MAX=$(( TOTAL_MEM_KB / 10 ))
[[ $FILE_MAX -lt 1048576 ]] && FILE_MAX=1048576

# TCP 内存（页数，每页4KB）
TCP_MEM_MIN=$(( TOTAL_MEM_KB / 32 ))
TCP_MEM_PRESSURE=$(( TOTAL_MEM_KB / 8 ))
TCP_MEM_MAX=$(( TOTAL_MEM_KB / 4 ))

log "计算参数: conntrack_max=${CONNTRACK_MAX}, file_max=${FILE_MAX}"

cat > /etc/sysctl.d/99-vps-optimize.conf << SYSCTL_EOF
############################################################################
# VPS 全面优化内核参数 - Debian 12
# 生成时间: $(date '+%Y-%m-%d %H:%M:%S')
# 系统内存: ${TOTAL_MEM_MB}MB  CPU核心: ${CPU_CORES}
############################################################################

#===========================================================================
# 一、文件系统优化
#===========================================================================
# 系统级最大文件描述符数
fs.file-max = ${FILE_MAX}

# inotify 监控限制（Docker/1Panel 需要较大值）
fs.inotify.max_user_watches = 524288
fs.inotify.max_user_instances = 8192
fs.inotify.max_queued_events = 32768

# 允许 suid/sgid 程序 core dump (安全考虑可设为0)
fs.suid_dumpable = 0

# AIO 最大数量
fs.aio-max-nr = 1048576

#===========================================================================
# 二、内存和虚拟内存优化
#===========================================================================
# 降低 swap 使用倾向（1-10适合有SSD的VPS）
vm.swappiness = 5

# 减少 inode/dentry 缓存回收倾向
vm.vfs_cache_pressure = 50

# 脏页写回策略
# 脏页占总内存比例达到此值时，后台开始写回
vm.dirty_background_ratio = 5
# 脏页占总内存比例达到此值时，前台进程阻塞写回
vm.dirty_ratio = 15
# 脏页最大存活时间 (1/100秒)
vm.dirty_expire_centisecs = 3000
# 写回线程唤醒间隔
vm.dirty_writeback_centisecs = 500

# 内存过量分配策略 (1=允许)
vm.overcommit_memory = 1

# 最大内存映射区域数（Docker环境需要）
vm.max_map_count = 1048576

# 最小空闲内存（KB）
vm.min_free_kbytes = 65536

# panic on OOM
vm.panic_on_oom = 0

#===========================================================================
# 三、网络核心参数
#===========================================================================
# 网络设备接收队列长度 - 高并发关键参数
net.core.netdev_max_backlog = 65536

# 未被 accept 的连接队列最大长度 (listen backlog)
net.core.somaxconn = 65535

# socket 接收/发送缓冲区默认值 (256KB)
net.core.rmem_default = 262144
net.core.wmem_default = 262144

# socket 接收/发送缓冲区最大值 (32MB)
net.core.rmem_max = 33554432
net.core.wmem_max = 33554432

# 网络设备接收时的 budget
net.core.netdev_budget = 600
net.core.netdev_budget_usecs = 20000

# 增加 optmem_max
net.core.optmem_max = 65536

# 统一 BPF JIT
net.core.bpf_jit_enable = 1

#===========================================================================
# 四、TCP/IP 协议栈优化
#===========================================================================
#--- TCP 连接管理 ---#
# TCP FIN 超时时间（默认60，减少TIME_WAIT）
net.ipv4.tcp_fin_timeout = 15

# 允许 TIME_WAIT 状态的 socket 被重用
net.ipv4.tcp_tw_reuse = 1

# TIME_WAIT 状态最大数量
net.ipv4.tcp_max_tw_buckets = 1048576

# TCP keepalive 参数（更快检测死连接）
# 空闲300秒后发送探测
net.ipv4.tcp_keepalive_time = 300
# 每30秒探测一次
net.ipv4.tcp_keepalive_intvl = 30
# 探测5次无响应判定连接死亡
net.ipv4.tcp_keepalive_probes = 5

# 最大 orphan socket 数量
net.ipv4.tcp_max_orphans = 262144

#--- TCP SYN 参数 ---#
# SYN 队列最大长度
net.ipv4.tcp_max_syn_backlog = 65536

# SYN 重试次数（减少 SYN 攻击影响）
net.ipv4.tcp_syn_retries = 3
net.ipv4.tcp_synack_retries = 3

# 启用 SYN Cookie（SYN Flood 防护必开）
net.ipv4.tcp_syncookies = 1

#--- TCP 缓冲区 ---#
# TCP 内存 (pages)：最小/压力/最大
net.ipv4.tcp_mem = ${TCP_MEM_MIN} ${TCP_MEM_PRESSURE} ${TCP_MEM_MAX}

# TCP 读缓冲区：最小/默认/最大 (bytes)
net.ipv4.tcp_rmem = 4096 87380 33554432

# TCP 写缓冲区：最小/默认/最大 (bytes)
net.ipv4.tcp_wmem = 4096 65536 33554432

#--- TCP 高级特性 ---#
# TCP 快速打开 (TFO) - 客户端+服务端
net.ipv4.tcp_fastopen = 3

# 启用窗口缩放
net.ipv4.tcp_window_scaling = 1

# 启用时间戳（配合TW回收）
net.ipv4.tcp_timestamps = 1

# 启用 SACK（选择性确认）
net.ipv4.tcp_sack = 1
net.ipv4.tcp_dsack = 1
net.ipv4.tcp_fack = 1

# 启用 MTU 探测
net.ipv4.tcp_mtu_probing = 1
net.ipv4.tcp_base_mss = 1024

# 关闭慢启动重启(保持拥塞窗口)
net.ipv4.tcp_slow_start_after_idle = 0

# TCP 不保存路由缓存指标
net.ipv4.tcp_no_metrics_save = 1

# 启用 RFC1337：TIME-WAIT 暗杀防御
net.ipv4.tcp_rfc1337 = 1

# ECN (显式拥塞通知)
net.ipv4.tcp_ecn = 2

# 最大传送段生存时间内的重传次数
net.ipv4.tcp_retries1 = 3
net.ipv4.tcp_retries2 = 8

# 启用自动调优
net.ipv4.tcp_moderate_rcvbuf = 1

# 增加初始拥塞窗口（提升首次连接速度）
net.ipv4.tcp_adv_win_scale = 2

#--- UDP 优化 ---#
net.ipv4.udp_mem = ${TCP_MEM_MIN} ${TCP_MEM_PRESSURE} ${TCP_MEM_MAX}
net.ipv4.udp_rmem_min = 8192
net.ipv4.udp_wmem_min = 8192

#--- 本地端口范围 ---#
net.ipv4.ip_local_port_range = 1024 65535

#===========================================================================
# 五、Netfilter / 连接跟踪优化
#===========================================================================
# 最大跟踪连接数
net.netfilter.nf_conntrack_max = ${CONNTRACK_MAX}

# 各状态超时时间优化
net.netfilter.nf_conntrack_tcp_timeout_established = 7200
net.netfilter.nf_conntrack_tcp_timeout_time_wait = 30
net.netfilter.nf_conntrack_tcp_timeout_close_wait = 30
net.netfilter.nf_conntrack_tcp_timeout_fin_wait = 30
net.netfilter.nf_conntrack_tcp_timeout_syn_sent = 30
net.netfilter.nf_conntrack_tcp_timeout_syn_recv = 15
net.netfilter.nf_conntrack_udp_timeout = 30
net.netfilter.nf_conntrack_udp_timeout_stream = 60
net.netfilter.nf_conntrack_icmp_timeout = 10

# 宽松模式处理（Docker环境兼容）
net.netfilter.nf_conntrack_tcp_be_liberal = 1

#===========================================================================
# 六、IPv4 网络安全
#===========================================================================
# 开启 IP 转发（Docker/1Panel 必需）
net.ipv4.ip_forward = 1

# 禁用 ICMP 重定向接受
net.ipv4.conf.all.accept_redirects = 0
net.ipv4.conf.default.accept_redirects = 0
net.ipv4.conf.all.secure_redirects = 0
net.ipv4.conf.default.secure_redirects = 0

# 禁止发送 ICMP 重定向
net.ipv4.conf.all.send_redirects = 0
net.ipv4.conf.default.send_redirects = 0

# 启用源地址验证 (反欺骗)
net.ipv4.conf.all.rp_filter = 1
net.ipv4.conf.default.rp_filter = 1

# 不接受源路由包
net.ipv4.conf.all.accept_source_route = 0
net.ipv4.conf.default.accept_source_route = 0

# 记录火星包 (不可能的源地址)
net.ipv4.conf.all.log_martians = 1
net.ipv4.conf.default.log_martians = 1

# ICMP 速率限制
net.ipv4.icmp_ratelimit = 100
net.ipv4.icmp_ratemask = 88089

# 忽略 ICMP 广播回应（Smurf 防护）
net.ipv4.icmp_echo_ignore_broadcasts = 1

# 忽略虚假的 ICMP 错误响应
net.ipv4.icmp_ignore_bogus_error_responses = 1

# ARP 优化
net.ipv4.neigh.default.gc_thresh1 = 1024
net.ipv4.neigh.default.gc_thresh2 = 4096
net.ipv4.neigh.default.gc_thresh3 = 8192
net.ipv4.neigh.default.gc_stale_time = 120

#===========================================================================
# 七、IPv6 配置
#===========================================================================
# IPv6 转发（Docker 需要）
net.ipv6.conf.all.forwarding = 1

# IPv6 安全设置
net.ipv6.conf.all.accept_redirects = 0
net.ipv6.conf.default.accept_redirects = 0
net.ipv6.conf.all.accept_source_route = 0
net.ipv6.conf.default.accept_source_route = 0

# 如果不需要 IPv6 可以在这里禁用
# net.ipv6.conf.all.disable_ipv6 = 1
# net.ipv6.conf.default.disable_ipv6 = 1

#===========================================================================
# 八、内核安全参数
#===========================================================================
# 限制 dmesg 访问
kernel.dmesg_restrict = 1

# 禁止非特权用户使用 BPF
kernel.unprivileged_bpf_disabled = 1

# 限制 ptrace 作用域
kernel.yama.ptrace_scope = 2

# 限制内核指针泄露
kernel.kptr_restrict = 2

# 性能事件限制
kernel.perf_event_paranoid = 2

# SysRq 限制 (允许 sync 和 reboot)
kernel.sysrq = 176

# PID 最大值
kernel.pid_max = 4194304

# 消息队列
kernel.msgmax = 65536
kernel.msgmnb = 65536

# 共享内存
kernel.shmmax = $(( TOTAL_MEM_KB * 1024 / 2 ))
kernel.shmall = $(( TOTAL_MEM_KB * 1024 / 4096 / 2 ))

SYSCTL_EOF

#--- 设置 conntrack hashsize ---#
log "设置 conntrack hashsize..."
if [[ -f /sys/module/nf_conntrack/parameters/hashsize ]]; then
    echo "$CONNTRACK_BUCKETS" > /sys/module/nf_conntrack/parameters/hashsize 2>/dev/null || true
fi

# 持久化 hashsize
mkdir -p /etc/modprobe.d
echo "options nf_conntrack hashsize=${CONNTRACK_BUCKETS}" > /etc/modprobe.d/nf_conntrack.conf

#--- 加载必要模块 ---#
modprobe nf_conntrack 2>/dev/null || true

#--- 应用 sysctl 参数 ---#
log "应用内核参数..."
sysctl --system 2>&1 | tail -5

log "✅ 内核参数优化完成"

# ====== 追加到 99-vps-optimize.conf 中 ======
cat >> /etc/sysctl.d/99-vps-optimize.conf << 'EXTRA_EOF'
#===========================================================================
# 九、高级网络优化 (新增)
#===========================================================================
# TCP Pacing (配合BBR)
net.ipv4.tcp_pacing_ss_ratio = 200
net.ipv4.tcp_pacing_ca_ratio = 120
# 初始拥塞窗口 (initcwnd=10 是RFC6928推荐)
# 需通过 ip route 设置, sysctl 不支持
# ip route change default via <gw> dev <iface> initcwnd 10 initrwnd 10
# TCP 自动协调接收窗口
net.ipv4.tcp_moderate_rcvbuf = 1
# 关闭 TCP 慢启动重启（长连接保持窗口）
net.ipv4.tcp_slow_start_after_idle = 0
# 启用 TCP Low Latency 模式
net.ipv4.tcp_low_latency = 1
# TCP 拯救（重传优化）
net.ipv4.tcp_frto = 2
# TCP 早期重传
net.ipv4.tcp_early_retrans = 3
# TCP 空间回收
net.ipv4.tcp_abort_on_overflow = 0
# 增加 IPv6 路由缓存
net.ipv6.route.gc_thresh = 16384
net.ipv6.route.max_size = 16384
#===========================================================================
# 十、Docker/容器 兼容性优化 (新增)
#===========================================================================
# bridge-nf-call (Docker 需要)
net.bridge.bridge-nf-call-iptables = 1
net.bridge.bridge-nf-call-ip6tables = 1
net.bridge.bridge-nf-call-arptables = 1
# 容器命名空间限制
user.max_user_namespaces = 15000
user.max_mnt_namespaces = 15000
user.max_net_namespaces = 15000
EXTRA_EOF
# ====== 设置 initcwnd/initrwnd ======
log "设置 TCP 初始拥塞窗口..."
DEFAULT_ROUTE=$(ip route show default | head -1)
if [[ -n "$DEFAULT_ROUTE" ]]; then
    ip route change $DEFAULT_ROUTE initcwnd 10 initrwnd 10 2>/dev/null && \
        log "  initcwnd=10, initrwnd=10 已设置" || true
fi
# 持久化 initcwnd
cat > /etc/networkd-dispatcher/routable.d/50-initcwnd.sh << 'INITEOF'
#!/bin/bash
DEFAULT_ROUTE=$(ip route show default | head -1)
[[ -n "$DEFAULT_ROUTE" ]] && ip route change $DEFAULT_ROUTE initcwnd 10 initrwnd 10 2>/dev/null
INITEOF
chmod +x /etc/networkd-dispatcher/routable.d/50-initcwnd.sh 2>/dev/null || true
# 也通过 cron 保证
echo "@reboot root sleep 10 && ip route change \$(ip route show default | head -1) initcwnd 10 initrwnd 10 2>/dev/null" \
    > /etc/cron.d/initcwnd
# 加载 bridge 模块 (Docker 需要)
modprobe br_netfilter 2>/dev/null || true
echo "br_netfilter" > /etc/modules-load.d/br_netfilter.conf
sysctl --system 2>&1 | tail -3
log "✅ 内核参数增强完成"


