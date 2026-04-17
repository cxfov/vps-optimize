#!/usr/bin/env bash
############################################################################
# modules/04-ulimit.sh - 系统资源限制优化
############################################################################

header "模块 04: 系统资源限制优化"

#--- 1. security/limits.conf ---#
log "配置 /etc/security/limits.conf..."
backup_file /etc/security/limits.conf

cat > /etc/security/limits.d/99-optimize.conf << 'EOF'
############################################################################
# 系统资源限制优化
############################################################################

# 所有用户打开文件描述符限制
*               soft    nofile          1048576
*               hard    nofile          1048576

# root 用户
root            soft    nofile          1048576
root            hard    nofile          1048576

# 最大进程数
*               soft    nproc           655360
*               hard    nproc           655360
root            soft    nproc           unlimited
root            hard    nproc           unlimited

# core dump 大小（安全考虑设为0）
*               soft    core            0
*               hard    core            0

# 最大内存锁定
*               soft    memlock         unlimited
*               hard    memlock         unlimited

# 最大待处理信号数
*               soft    sigpending      655360
*               hard    sigpending      655360

# 最大消息队列
*               soft    msgqueue        819200
*               hard    msgqueue        819200

# 最大栈大小
*               soft    stack           65536
*               hard    stack           65536
EOF

#--- 2. PAM 配置确保 limits 生效 ---#
log "确保 PAM limits 模块已启用..."
if ! grep -q "pam_limits.so" /etc/pam.d/common-session 2>/dev/null; then
    echo "session required pam_limits.so" >> /etc/pam.d/common-session
fi
if ! grep -q "pam_limits.so" /etc/pam.d/common-session-noninteractive 2>/dev/null; then
    echo "session required pam_limits.so" >> /etc/pam.d/common-session-noninteractive
fi

#--- 3. systemd 系统级限制 ---#
log "配置 systemd 系统级资源限制..."

mkdir -p /etc/systemd/system.conf.d
cat > /etc/systemd/system.conf.d/limits.conf << 'EOF'
[Manager]
DefaultLimitNOFILE=1048576
DefaultLimitNPROC=655360
DefaultLimitMEMLOCK=infinity
DefaultLimitCORE=0
DefaultTasksMax=infinity
EOF

mkdir -p /etc/systemd/user.conf.d
cat > /etc/systemd/user.conf.d/limits.conf << 'EOF'
[Manager]
DefaultLimitNOFILE=1048576
DefaultLimitNPROC=655360
DefaultLimitMEMLOCK=infinity
DefaultTasksMax=infinity
EOF

#--- 4. Docker daemon 限制（为 1Panel 准备）---#
log "配置 Docker 资源限制..."
mkdir -p /etc/docker

# 如果 Docker 已安装，配置 daemon.json
if command -v docker &>/dev/null || [[ -d /etc/docker ]]; then
    # 检查并合并现有配置
    if [[ -f /etc/docker/daemon.json ]]; then
        backup_file /etc/docker/daemon.json
        # 使用 jq 合并（如果可用）
        if command -v jq &>/dev/null; then
            TMP_DOCKER=$(mktemp)
            jq '. + {
                "log-driver": "json-file",
                "log-opts": {"max-size": "20m", "max-file": "3"},
                "default-ulimits": {
                    "nofile": {"Name": "nofile", "Hard": 1048576, "Soft": 1048576}
                },
                "storage-driver": "overlay2",
                "max-concurrent-downloads": 10,
                "max-concurrent-uploads": 5
            }' /etc/docker/daemon.json > "$TMP_DOCKER" 2>/dev/null && \
            mv "$TMP_DOCKER" /etc/docker/daemon.json
        fi
    else
        cat > /etc/docker/daemon.json << 'DOCKEREOF'
{
    "log-driver": "json-file",
    "log-opts": {
        "max-size": "20m",
        "max-file": "3"
    },
    "default-ulimits": {
        "nofile": {
            "Name": "nofile",
            "Hard": 1048576,
            "Soft": 1048576
        }
    },
    "storage-driver": "overlay2",
    "max-concurrent-downloads": 10,
    "max-concurrent-uploads": 5
}
DOCKEREOF
    fi
fi

#--- 5. systemd 重新加载 ---#
systemctl daemon-reload

log "当前 ulimit 状态:"
echo "  soft nofile: $(ulimit -Sn)"
echo "  hard nofile: $(ulimit -Hn)"
echo "  soft nproc:  $(ulimit -Su)"
echo "  hard nproc:  $(ulimit -Hu)"

log "✅ 资源限制优化完成（完全生效需重新登录或重启）"
