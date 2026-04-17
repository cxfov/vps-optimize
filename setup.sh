#!/usr/bin/env bash
############################################################################
# setup.sh - 一键部署优化脚本 (修正版)
############################################################################

set -euo pipefail

INSTALL_DIR="/root/vps-optimize"
GREEN='\033[0;32m'; CYAN='\033[0;36m'; NC='\033[0m'

echo -e "${CYAN}正在部署 VPS 优化脚本到 ${INSTALL_DIR}...${NC}"

# 修正: 补全 tests/reports/.tools 目录
mkdir -p "${INSTALL_DIR}"/{modules,tests,config,logs,backups,reports,.tools}

echo -e "${GREEN}目录结构已创建${NC}"
echo ""
echo "  请将脚本文件放入对应目录后执行:"
echo ""
echo "  cd ${INSTALL_DIR}"
echo "  chmod +x optimize.sh rollback.sh"
echo "  chmod +x modules/*.sh tests/*.sh"
echo ""
echo "  ./optimize.sh            # 交互式菜单"
echo "  ./optimize.sh --test     # 仅测试"
echo "  ./optimize.sh --all      # 仅优化"
echo "  ./optimize.sh --full     # 测试+优化"
echo ""
echo -e "${GREEN}部署完成!${NC}"
