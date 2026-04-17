#!/usr/bin/env bash
############################################################################
# install.sh - 一键创建整个项目目录和框架
# 用法: bash install.sh
############################################################################

set -euo pipefail

DIR="/root/vps-optimize"
echo "创建项目结构: $DIR"

mkdir -p "$DIR"/{modules,tests,config,logs,backups,reports,.tools}

echo "目录结构已创建"
echo ""
echo "请按如下步骤操作:"
echo "  1. 将脚本内容写入对应文件:"
echo "     $DIR/optimize.sh"
echo "     $DIR/rollback.sh"
echo "     $DIR/tests/T01-system-info.sh ~ T08-full-bench.sh"
echo "     $DIR/modules/01-system-base.sh ~ 13-cpu-scheduler.sh"
echo ""
echo "  2. 授予执行权限:"
echo "     chmod +x $DIR/optimize.sh $DIR/rollback.sh"
echo "     chmod +x $DIR/tests/*.sh $DIR/modules/*.sh"
echo ""
echo "  3. 运行:"
echo "     cd $DIR"
echo ""
echo "     # 交互式菜单"
echo "     ./optimize.sh"
echo ""
echo "     # 仅跑测试"
echo "     ./optimize.sh --test"
echo ""
echo "     # 仅跑优化"
echo "     ./optimize.sh --all"
echo ""
echo "     # 全部(先测试后优化)"
echo "     ./optimize.sh --full"
