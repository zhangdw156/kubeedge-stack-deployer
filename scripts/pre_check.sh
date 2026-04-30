#!/bin/bash
# Pre-flight checks for K8s cluster deployment

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

MASTER_IP="${1:-}"
NODE_IPS="${2:-}"
SSH_USER="${3:-gstria}"

if [ -z "$MASTER_IP" ]; then
    echo "用法: $0 <master_ip> [node_ips] [ssh_user]"
    echo "示例: $0 192.168.1.221 '192.168.1.222 192.168.1.223' gstria"
    exit 1
fi

ALL_IPS="$MASTER_IP $NODE_IPS"

echo "=========================================="
echo "K8s 集群部署前检查"
echo "=========================================="
echo ""

PASS=0
FAIL=0

# Check SSH connectivity
echo ">>> 检查 SSH 连接..."
for ip in $ALL_IPS; do
    if ssh -o ConnectTimeout=5 -o BatchMode=yes $SSH_USER@$ip "echo OK" 2>/dev/null; then
        echo "✓ SSH连接 $ip 成功"
        PASS=$((PASS+1))
    else
        echo "✗ SSH连接 $ip 失败"
        FAIL=$((FAIL+1))
    fi
done
echo ""

# Check sudo NOPASSWD
echo ">>> 检查 sudo NOPASSWD..."
for ip in $ALL_IPS; do
    if ssh $SSH_USER@$ip "sudo -n whoami" 2>/dev/null | grep -q root; then
        echo "✓ sudo NOPASSWD $ip 已配置"
        PASS=$((PASS+1))
    else
        echo "✗ sudo NOPASSWD $ip 未配置"
        FAIL=$((FAIL+1))
    fi
done
echo ""

# Check swap
echo ">>> 检查 swap 状态..."
for ip in $ALL_IPS; do
    swap=$(ssh $SSH_USER@$ip "free | grep Swap | awk '{print \$2}'")
    if [ "$swap" = "0" ]; then
        echo "✓ swap $ip 已关闭"
        PASS=$((PASS+1))
    else
        echo "✗ swap $ip 未关闭 (大小: $swap)"
        FAIL=$((FAIL+1))
    fi
done
echo ""

# Check OS version
echo ">>> 检查操作系统..."
for ip in $ALL_IPS; do
    os=$(ssh $SSH_USER@$ip "cat /etc/os-release | grep PRETTY_NAME | cut -d= -f2 | tr -d '\"'" 2>/dev/null)
    echo "  $ip: $os"
    if echo "$os" | grep -qi "ubuntu"; then
        PASS=$((PASS+1))
    else
        echo "✗ $ip 不是 Ubuntu"
        FAIL=$((FAIL+1))
    fi
done
echo ""

# Check containerd
echo ">>> 检查 containerd..."
for ip in $ALL_IPS; do
    if ssh $SSH_USER@$ip "sudo systemctl is-active containerd" 2>/dev/null | grep -q active; then
        echo "✓ containerd $ip 运行中"
        PASS=$((PASS+1))
    else
        echo "  containerd $ip 未安装或未运行 (KubeKey会安装)"
    fi
done
echo ""

# Summary
echo "=========================================="
echo "检查结果: 通过 $PASS, 失败 $FAIL"
echo "=========================================="

if [ $FAIL -gt 0 ]; then
    echo ""
    echo "⚠ 存在问题，请修复后再部署:"
    echo "1. 确保SSH免密登录已配置"
    echo "2. 确保sudo NOPASSWD已配置 (/etc/sudoers)"
    echo "3. 确保swap已关闭 (swapoff -a)"
    echo ""
    exit 1
else
    echo ""
    echo "✓ 所有检查通过，可以开始部署"
    exit 0
fi