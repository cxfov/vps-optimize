```markdown
# VPS Tool v3.2 — Debian 12 全能测试 & 优化工具

> 一套模块化的 VPS 性能测试 + 系统全面优化自动化脚本  
> 兼容 Debian 12 / 1Panel 面板 / Docker 环境

---

## 📋 目录

- [功能概览](#功能概览)
- [快速开始](#快速开始)
- [详细用法](#详细用法)
- [项目结构](#项目结构)
- [模块说明](#模块说明)
- [测试模块说明](#测试模块说明)
- [优化效果参数表](#优化效果参数表)
- [常用命令速查](#常用命令速查)
- [回滚与恢复](#回滚与恢复)
- [注意事项](#注意事项)
- [FAQ](#faq)

---

## 功能概览

### 🔍 性能测试 (8 项)

| 编号 | 功能 | 说明 |
|------|------|------|
| T1 | 硬件/系统信息 | CPU/内存/磁盘/网络/虚拟化类型/时区 完整信息 |
| T2 | CPU 基准测试 | sysbench / openssl / 圆周率 / 压缩性能 |
| T3 | 内存基准测试 | 顺序/随机读写带宽 / tmpfs / 延迟估算 |
| T4 | 磁盘 I/O 测试 | dd / fio 4K随机/1M顺序/混合读写 / IOPS评级 |
| T5 | 网络带宽测速 | Speedtest / iperf3 / CDN多节点下载 / 三网测速 |
| T6 | 路由追踪 | Ping延迟(12节点) / MTR追踪 / NextTrace回程 / 线路识别 |
| T7 | IP质量/解锁检测 | IP风控评分 / 黑名单 / AI服务 / 流媒体 / 常用服务 |
| T8 | 综合跑分 | YABS / Bench.sh / LemonBench / UnixBench / Geekbench 6 |

### ⚡ 系统优化 (13 项)

| 编号 | 功能 | 关键效果 |
|------|------|----------|
| 1 | 系统基础 | 时区选择 / 工具安装 / 时间同步 / 日志优化 |
| 2 | 内核参数 | 高并发队列 / TCP缓冲区 / conntrack / 安全参数 |
| 3 | BBR | 拥塞控制算法 + fq队列 |
| 4 | 资源限制 | 文件描述符 100万 / ulimit / systemd limits |
| 5 | 安全加固 | Fail2Ban / 自动安全更新 / 审计日志 / 密码策略 |
| 6 | SSH加固 | 算法加固 / 暴力破解防护 / Host Key重生成 |
| 7 | 防火墙 | nftables / 端口扫描防护 / SSH限速 / IP黑名单 |
| 8 | 自动维护 | 定时清理 / 安全巡检 / 性能监控 / sysinfo命令 |
| 9 | 磁盘I/O | 调度器优化 / readahead / noatime / udev持久化 |
| 10 | 网卡优化 | GRO/GSO/TSO / Ring Buffer / RPS/RFS多核分发 |
| 11 | DNS优化 | 本地缓存 / DoT加密 / 预热 / dnsmasq |
| 12 | 内存/ZRAM | ZRAM压缩交换 / THP策略 / swappiness / OOM |
| 13 | CPU调度 | 频率策略 / 调度器参数 / IRQ均衡 / C-State |

---

## 快速开始

### 前置要求

- 系统: **Debian 12** (Debian 11 基本兼容)
- 权限: **root**
- 网络: 能访问外网

### 一键部署

```bash
# 方式一: Git 克隆 (推荐)
cd /root
git clone https://github.com/你的仓库地址/vps-optimize.git
cd vps-optimize
chmod +x optimize.sh rollback.sh
chmod +x modules/*.sh tests/*.sh

# 方式二: 手动上传
# 将整个 vps-optimize 目录上传到 /root/ 后:
cd /root/vps-optimize
chmod +x optimize.sh rollback.sh
chmod +x modules/*.sh tests/*.sh

# 方式三: 仅创建目录结构 (然后手动放文件)
bash setup.sh
```

### 三步走流程

```bash
# 第 1 步: 先测试, 看看这台机器值不值得用
./optimize.sh --test

# 第 2 步: 满意 → 一键全部优化
./optimize.sh --all

# 第 3 步: 重启生效
reboot
```

---

## 详细用法

### 交互式菜单 (推荐新手)

```bash
cd /root/vps-optimize
./optimize.sh
```

进入后显示如下菜单, 输入对应编号即可:

```
  ━━━━━━━━━━━━━━━ 🔍 性能测试 ━━━━━━━━━━━━━━━
  [T1]  📊 服务器硬件/系统信息总览
  [T2]  🧮 CPU 基准测试
  ...
  [TA]  🚀 全部测试 一键跑完

  ━━━━━━━━━━━━━━━ ⚡ 系统优化 ━━━━━━━━━━━━━━━
  [1]   📦 系统基础优化 (含时区)
  [2]   ⚙️  内核参数深度优化
  ...
  [OA]  🚀 全部优化 一键执行

  ━━━━━━━━━━━━━━━ 🛠️  工具 ━━━━━━━━━━━━━━━━━
  [TZ]  🕐 时区设置
  [S]   📋 系统状态
  [R]   ⏪ 回滚
  [0]   ❌ 退出
```

### 命令行参数 (适合脚本/自动化)

```bash
# 仅运行全部测试
./optimize.sh --test
./optimize.sh -t

# 仅运行全部优化
./optimize.sh --all
./optimize.sh -a

# 测试 + 优化 一步到位
./optimize.sh --full
./optimize.sh -f
```

### 单独运行某个模块

通过菜单选择编号即可, 例如:

- 输入 `T1` → 仅查看硬件信息
- 输入 `3` → 仅启用 BBR
- 输入 `7` → 仅配置防火墙
- 输入 `TZ` → 仅设置时区

### 时区设置说明

脚本会自动通过 IP 地理定位识别服务器所在地时区, 让你选择:

```
  当前系统时区:   UTC
  服务器所在地:   United States / Los Angeles
  所在地时区:     America/Los_Angeles

  [1]  保持当前: UTC
  [2]  所在地时区: America/Los_Angeles
  [3]  UTC
  [4]  手动输入
```

常用时区:
| 时区 | 地区 |
|------|------|
| `Asia/Shanghai` | 中国 |
| `Asia/Tokyo` | 日本 |
| `Asia/Singapore` | 新加坡 |
| `Asia/Hong_Kong` | 香港 |
| `America/Los_Angeles` | 美国西部 |
| `America/New_York` | 美国东部 |
| `Europe/London` | 英国 |
| `UTC` | 协调世界时 |

---

## 项目结构

```
/root/vps-optimize/
│
├── optimize.sh              # 主入口脚本
├── rollback.sh              # 一键回滚
├── setup.sh                 # 目录初始化器
├── README.md                # 本文件
│
├── modules/                 # 优化模块 (13个)
│   ├── 01-system-base.sh
│   ├── 02-kernel-params.sh
│   ├── 03-bbr.sh
│   ├── 04-ulimit.sh
│   ├── 05-security.sh
│   ├── 06-ssh-hardening.sh
│   ├── 07-firewall.sh
│   ├── 08-auto-maintenance.sh
│   ├── 09-io-disk.sh
│   ├── 10-network-interface.sh
│   ├── 11-dns-optimize.sh
│   ├── 12-memory-zram.sh
│   └── 13-cpu-scheduler.sh
│
├── tests/                   # 测试模块 (8个)
│   ├── T01-system-info.sh
│   ├── T02-cpu-bench.sh
│   ├── T03-memory-bench.sh
│   ├── T04-disk-bench.sh
│   ├── T05-network-speed.sh
│   ├── T06-network-route.sh
│   ├── T07-ip-quality.sh
│   └── T08-full-bench.sh
│
├── config/                  # 配置文件 (预留)
├── logs/                    # 运行日志 (自动生成)
├── backups/                 # 原始配置备份 (自动生成)
├── reports/                 # 测试报告 (自动生成)
└── .tools/                  # 下载的工具缓存 (自动生成)
```

---

## 模块说明

### 模块 1 — 系统基础优化

**做了什么:**
- 时区设置 (智能识别 + 用户选择)
- 系统全量更新 (`apt upgrade`)
- 安装 40+ 常用运维工具
- chrony NTP 时间同步
- haveged 随机数熵增强
- journald 日志大小限制 (256MB)
- bash 历史命令优化 (带时间戳)
- vim 默认配置优化
- 禁用 bluetooth/avahi 等无用服务

### 模块 2 — 内核参数

**做了什么:**
- 根据内存大小动态计算参数
- somaxconn / backlog → 65535
- TCP 缓冲区最大 32MB
- conntrack 表和超时优化
- TCP keepalive / FIN / TIME_WAIT 优化
- TCP Fast Open (TFO) 启用
- 初始拥塞窗口 initcwnd=10
- IPv4/IPv6 转发 (Docker需要)
- 网络安全参数 (反欺骗等)

**生成的文件:**
- `/etc/sysctl.d/99-vps-optimize.conf`

### 模块 3 — BBR

**做了什么:**
- 加载 tcp_bbr 内核模块
- 设置拥塞算法为 bbr
- 设置排队规则为 fq
- 网卡 txqueuelen / GRO/GSO/TSO

**生成的文件:**
- `/etc/sysctl.d/50-bbr.conf`
- `/etc/modules-load.d/tcp_bbr.conf`

### 模块 4 — 资源限制

**做了什么:**
- nofile 限制 → 1,048,576
- nproc 限制 → 655,360
- systemd DefaultLimitNOFILE
- Docker daemon.json ulimits
- PAM limits 确保生效

### 模块 5 — 安全加固

**做了什么:**
- Fail2Ban 安装配置 (SSH防暴力, 增量封禁)
- 内核安全参数 (ptrace/kptr/dmesg限制)
- 禁用危险内核模块 (USB/蓝牙/不常用文件系统)
- unattended-upgrades 自动安全更新
- auditd 审计日志 (关键文件监控)
- 密码策略加强

### 模块 6 — SSH 加固

**做了什么:**
- 重新生成 Ed25519 + RSA-4096 Host Key
- 加密算法限制为安全算法
- 移除弱 DH 模数 (< 3071 bit)
- MaxAuthTries=3, LoginGraceTime=30
- 禁用 X11/Agent/StreamLocal 转发
- 自动检测 OpenSSH 版本兼容性

**⚠️ 重要:** 默认保留密码登录。配置好 SSH 密钥后需手动修改:
```bash
vim /etc/ssh/sshd_config.d/99-hardening.conf
# 将 PasswordAuthentication yes 改为 no
systemctl reload ssh
```

### 模块 7 — 防火墙

**做了什么:**
- nftables 规则 (默认 INPUT DROP)
- 开放端口: SSH, 80, 443, 8888(1Panel)
- SSH 暴力破解限速 (4次/分钟)
- TCP 无效标志组合丢弃
- IP 黑名单集合 (动态超时)
- Docker 桥接网络放行
- **`fw` 命令** 便捷管理

**`fw` 命令用法:**
```bash
fw status              # 查看所有规则
fw ports               # 查看开放端口
fw add-port 8080       # 添加端口
fw del-port 8080       # 删除端口
fw ban 1.2.3.4         # 封禁IP (默认24h)
fw ban 1.2.3.4 7d      # 封禁7天
fw unban 1.2.3.4       # 解封
fw banned              # 查看封禁列表
fw save                # 保存当前规则
fw reload              # 重新加载
```

### 模块 8 — 自动维护

**安装的定时任务:**
| 频率 | 任务 | 脚本 |
|------|------|------|
| 每小时 | 性能指标记录 | `/usr/local/bin/perf-monitor.sh` |
| 每天 3:00 | 安全巡检 | `/usr/local/bin/security-check.sh` |
| 每周日 4:00 | 系统清理 | `/usr/local/bin/system-cleanup.sh` |

**安装的命令:**
```bash
sysinfo    # 系统状态速览 (随时可用)
```

### 模块 9–13 — 深度优化

| 模块 | 要点 |
|------|------|
| 9 磁盘 | SSD→none调度器, HDD→mq-deadline, noatime, readahead |
| 10 网卡 | RPS/RFS多核分发, XPS, Ring Buffer, 开机自启服务 |
| 11 DNS | systemd-resolved缓存, DoT加密, dnsmasq(Docker), 预热 |
| 12 内存 | ZRAM(zstd压缩), 透明大页madvise, swappiness动态调整 |
| 13 CPU | performance/schedutil调频, irqbalance, 内核版本兼容 |

---

## 测试模块说明

### T7 — IP 质量 & 解锁检测

检测覆盖范围:

**AI 服务 (6项):**
- ChatGPT / OpenAI (API + cdn-cgi/trace地区)
- Claude / Anthropic (网页 + API)
- Google Gemini (网页 + API)
- Meta AI
- Microsoft Copilot
- Perplexity AI

**流媒体 (6项):**
- Netflix (自制剧/完整解锁 双标题检测)
- YouTube Premium (地区识别)
- Disney+ (GraphQL API)
- Amazon Prime Video
- Spotify (地区识别)
- TikTok (region API)

**IP 质量 (4项):**
- ip-api.com (ISP/AS/代理/数据中心检测)
- ipinfo.io (归属信息)
- Scamalytics (欺诈评分 0-100)
- ipregistry.co (VPN/Tor/中继检测)

**黑名单 (8项):**
Spamhaus / SpamCop / Barracuda / UCEPROTECT / SORBS / CBL / S5H / DroneBL

**其他服务 (5项):**
Cloudflare WARP / GitHub / Docker Hub / Telegram / Wikipedia

**外部全面检测工具 (可选):**
- MediaUnlockTest (Go二进制, 速度快)
- check.unlock.media (Shell脚本)

---

## 优化效果参数表

| 参数 | 默认值 | 优化后 | 用途 |
|------|--------|--------|------|
| `net.core.somaxconn` | 4096 | 65535 | Listen队列 |
| `net.core.netdev_max_backlog` | 1000 | 65536 | 网卡接收队列 |
| `net.ipv4.tcp_max_syn_backlog` | 128 | 65536 | SYN队列 |
| `fs.file-max` | 65535 | ~100万 | 系统文件描述符 |
| `ulimit -n` | 1024 | 1048576 | 进程文件描述符 |
| `net.ipv4.tcp_congestion_control` | cubic | bbr | 拥塞控制 |
| `net.ipv4.ip_local_port_range` | 32768-60999 | 1024-65535 | 本地端口范围 |
| `net.ipv4.tcp_fin_timeout` | 60 | 15 | FIN超时 |
| `net.ipv4.tcp_tw_reuse` | 0 | 1 | TIME_WAIT复用 |
| `net.ipv4.tcp_fastopen` | 0 | 3 | TCP快速打开 |
| `vm.swappiness` | 60 | 5/30 | Swap倾向 |

---

## 常用命令速查

### 优化后可用的命令

```bash
sysinfo                    # 系统状态速览 (一键查看全部关键信息)
fw status                  # 防火墙规则
fw add-port 8080           # 开放端口
fw ban 1.2.3.4             # 封禁IP
```

### 验证优化结果

```bash
# BBR
sysctl net.ipv4.tcp_congestion_control
# 期望: bbr

# 文件描述符
ulimit -n
# 期望: 1048576

# 连接队列
sysctl net.core.somaxconn
# 期望: 65535

# ZRAM
swapon --show
# 期望: 看到 /dev/zram0

# 磁盘调度器
cat /sys/block/*/queue/scheduler
# 期望 SSD: [none]

# Fail2Ban
fail2ban-client status sshd

# 防火墙
fw ports
```

### 日志位置

```bash
# 脚本运行日志
ls /root/vps-optimize/logs/

# 测试报告
ls /root/vps-optimize/reports/

# 性能监控记录
tail -20 /var/log/perf-monitor.log

# 安全巡检记录
tail -50 /var/log/security-check.log
```

---

## 回滚与恢复

每次执行优化时, 所有被修改的文件会自动备份到 `backups/` 目录。

### 完整回滚

```bash
cd /root/vps-optimize
./rollback.sh
# 选择备份编号 → 确认 → 自动恢复所有文件并删除优化配置
reboot
```

### 手动回滚某个配置

```bash
# 例: 仅回滚 SSH 配置
rm /etc/ssh/sshd_config.d/99-hardening.conf
systemctl reload ssh

# 例: 仅回滚内核参数
rm /etc/sysctl.d/99-vps-optimize.conf
rm /etc/sysctl.d/50-bbr.conf
sysctl --system

# 例: 仅回滚防火墙
rm /etc/nftables.conf
systemctl stop nftables
```

---

## 注意事项

### ⚠️ 安全相关

1. **SSH 密钥**: 优化后默认仍允许密码登录。请尽快:
   - 配置 SSH 公钥: `ssh-copy-id root@your-server`
   - 禁用密码登录: 修改 `/etc/ssh/sshd_config.d/99-hardening.conf` 中 `PasswordAuthentication no`
   - 重载: `systemctl reload ssh`

2. **防火墙端口**: 默认仅开放 22, 80, 443, 8888。需要其他端口:
   ```bash
   fw add-port 你的端口号
   fw save
   ```

3. **1Panel**: 安装 1Panel 前确认端口 8888 已开放。安装后若使用自定义端口:
   ```bash
   fw add-port 新端口
   fw save
   ```

### ⚠️ 兼容性

- **Docker**: 脚本已处理 IP 转发、bridge-nf-call、FORWARD 链放行等兼容性配置
- **1Panel**: 默认开放 8888 端口, Docker 相关参数已优化
- **DNS**: 如使用 1Panel 的 OpenResty, systemd-resolved 和 dnsmasq 不会冲突 (仅监听 127.0.0.1)
- **ZRAM**: 不影响已有的 swap 分区/文件, 作为高优先级补充

### ⚠️ 性能测试注意

- 磁盘 I/O 测试 (T4) 会写入临时文件, 测试完自动清理
- 网络测速 (T5) 会消耗数百MB流量
- 综合跑分 (T8) 中 UnixBench 耗时 20-40 分钟
- Geekbench 6 需要下载约 100MB 的二进制文件
- 所有测试工具首次运行会自动安装依赖

---

## FAQ

**Q: 脚本执行中断了怎么办?**  
A: 直接重新运行即可。所有模块都是幂等的 (重复执行不会出错)。单个模块失败不影响其他模块。

**Q: 优化后 SSH 连不上了?**  
A: 可能是防火墙端口或 SSH 配置问题。通过 VPS 控制台的 VNC/Console 登录后:
```bash
# 检查防火墙
nft list ruleset
# 检查 SSH
sshd -t
systemctl status ssh
# 紧急恢复
rm /etc/ssh/sshd_config.d/99-hardening.conf
systemctl reload ssh
```

**Q: 1Panel 安装后面板打不开?**  
A: 确认端口已开放:
```bash
fw add-port 你的1Panel端口
fw save
```

**Q: 如何修改 SSH 端口?**  
A: 
```bash
vim /etc/ssh/sshd_config.d/99-hardening.conf
# 取消注释并修改 Port 行
fw add-port 新端口     # 先开放新端口
systemctl reload ssh   # 重载
# 用新端口连接成功后:
fw del-port 22         # 关闭旧端口
fw save
```

**Q: 支持 Ubuntu 吗?**  
A: 当前仅测试 Debian 12。Ubuntu 22.04/24.04 大部分功能兼容, 但部分包名和服务名可能不同。

**Q: Docker 容器的 ulimit 没生效?**  
A: 需要重启 Docker:
```bash
systemctl restart docker
```

---

## 许可

MIT License — 自由使用, 自由修改, 风险自负。

生产环境使用前建议先在测试机上验证。
```
