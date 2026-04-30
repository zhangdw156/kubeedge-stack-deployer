#!/bin/bash
# 禁用 IPv6（所有节点）
# 用法: ./disable_ipv6.sh <node_ips> <ssh_user>

set -e

NODE_IPS="${1:-}"
SSH_USER="${2:-gstria}"

if [ -z "$NODE_IPS" ]; then
    echo "用法: $0 '<node_ips>' [ssh_user]"
    echo "示例: $0 '192.168.1.221 192.168.1.222 192.168.1.223' gstria"
    exit 1
fi

echo "=========================================="
echo "禁用 IPv6"
echo "=========================================="

for ip in $NODE_IPS; do
    echo ">>> 处理 $ip..."
    
    # 临时禁用
    ssh $SSH_USER@$ip "sudo sysctl -w net.ipv6.conf.all.disable_ipv6=1"
    ssh $SSH_USER@$ip "sudo sysctl -w net.ipv6.conf.lo.disable_ipv6=1"
    
    # 检查是否有配置文件
    ssh $SSH_USER@$ip "sudo rm -f /etc/sysctl.d/99-kubernetes.conf" || true
    
    # 写入配置文件
    ssh $SSH_USER@$ip 'echo "net.ipv6.conf.all.disable_ipv6=1" | sudo tee /etc/sysctl.d/99-kubernetes.conf'
    ssh $SSH_USER@$ip 'echo "net.ipv6.conf.lo.disable_ipv6=1" | sudo tee -a /etc/sysctl.d/99-kubernetes.conf'
    ssh $SSH_USER@$ip 'echo "net.bridge.bridge-nf-call-iptables=1" | sudo tee -a /etc/sysctl.d/99-kubernetes.conf'
    ssh $SSH_USER@$ip 'echo "net.bridge.bridge-nf-call-ip6tables=1" | sudo tee -a /etc/sysctl.d/99-kubernetes.conf'
    ssh $SSH_USER@$ip 'echo "net.ipv4.ip_forward=1" | sudo tee -a /etc/sysctl.d/99-kubernetes.conf'
    
    # 应用配置
    ssh $SSH_USER@$ip "sudo sysctl -p /etc/sysctl.d/99-kubernetes.conf"
    
    # 验证
    result=$(ssh $SSH_USER@$ip "cat /proc/sys/net/ipv6/conf/all/disable_ipv6")
    if [ "$result" = "1" ]; then
        echo "✓ $ip IPv6 已禁用"
    else
        echo "✗ $ip IPv6 禁用失败"
    fi
done

echo ""
echo "✓ 所有节点 IPv6 已禁用"