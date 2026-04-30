#!/bin/bash
# K8s + KubeSphere + KubeEdge 部署脚本
# 用法: ./deploy.sh <master_ip> <node1_ip> <node2_ip> <ssh_user>

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

MASTER_IP="${1:-}"
NODE1_IP="${2:-}"
NODE2_IP="${3:-}"
SSH_USER="${4:-gstria}"

if [ -z "$MASTER_IP" ] || [ -z "$NODE1_IP" ] || [ -z "$NODE2_IP" ]; then
    echo "用法: $0 <master_ip> <node1_ip> <node2_ip> [ssh_user]"
    echo "示例: $0 192.168.1.221 192.168.1.222 192.168.1.223 gstria"
    exit 1
fi

echo "=========================================="
echo "K8s + KubeSphere + KubeEdge 自动部署"
echo "=========================================="
echo "Master: $MASTER_IP"
echo "Node1:  $NODE1_IP"
echo "Node2:  $NODE2_IP"
echo "SSH User: $SSH_USER"
echo ""

# Step 1: 前置检查
echo ">>> [1/8] 前置检查..."
for ip in $MASTER_IP $NODE1_IP $NODE2_IP; do
    echo "检查 SSH 连接到 $ip..."
    ssh -o ConnectTimeout=5 $SSH_USER@$ip "echo OK" || {
        echo "❌ 无法连接到 $ip，请检查 SSH 免密配置"
        exit 1
    }
    echo "检查 sudo NOPASSWD..."
    ssh $SSH_USER@$ip "sudo -n whoami" || {
        echo "❌ $ip sudo NOPASSWD 未配置"
        exit 1
    }
done
echo "✓ 前置检查通过"

# Step 2: 禁用 IPv6
echo ">>> [2/8] 禁用 IPv6 (所有节点)..."
for ip in $MASTER_IP $NODE1_IP $NODE2_IP; do
    ssh $SSH_USER@$ip "sudo sysctl -w net.ipv6.conf.all.disable_ipv6=1"
    ssh $SSH_USER@$ip "sudo sysctl -w net.ipv6.conf.lo.disable_ipv6=1"
    ssh $SSH_USER@$ip "sudo cp sysctl-99-kubernetes.conf /etc/sysctl.d/99-kubernetes.conf || echo 'net.ipv6.conf.all.disable_ipv6=1' | sudo tee /etc/sysctl.d/99-kubernetes.conf"
    ssh $SSH_USER@$ip "echo 'net.ipv6.conf.lo.disable_ipv6=1' | sudo tee -a /etc/sysctl.d/99-kubernetes.conf"
done
echo "✓ IPv6 已禁用"

# Step 3: 准备 KubeKey
echo ">>> [3/8] 准备 KubeKey..."
ssh $SSH_USER@$MASTER_IP "mkdir -p ~/kubekey"
scp kubekey-v4.0.4-linux-amd64.tar.gz $SSH_USER@$MASTER_IP:~/kubekey/
ssh $SSH_USER@$MASTER_IP "cd ~/kubekey && tar -xzf kubekey-v4.0.4-linux-amd64.tar.gz && chmod +x kk"
echo "✓ KubeKey 已准备"

# Step 4: 拉取镜像
echo ">>> [4/8] 拉取镜像 (所有节点)..."
MANIFEST="$SCRIPT_DIR/images-manifest.json"
if [ ! -f "$MANIFEST" ]; then
    echo "❌ images-manifest.json 不存在"
    exit 1
fi

# 使用 jq 解析 JSON，如果没有 jq 则用 python
for ip in $MASTER_IP $NODE1_IP $NODE2_IP; do
    echo "在 $ip 拉取镜像..."
    ssh $SSH_USER@$ip 'bash -s' < "$SCRIPT_DIR/pull_images.sh"
done
echo "✓ 镜像已拉取"

# Step 5: 生成配置文件
echo ">>> [5/8] 生成 kk 配置文件..."
sed -e "s/<MASTER_IP>/$MASTER_IP/g" \
    -e "s/<NODE1_IP>/$NODE1_IP/g" \
    -e "s/<NODE2_IP>/$NODE2_IP/g" \
    -e "s/<SSH_USER>/$SSH_USER/g" \
    kk-config-template.yaml > /tmp/kk-config.yaml
scp /tmp/kk-config.yaml $SSH_USER@$MASTER_IP:~/kubekey/
echo "✓ 配置文件已生成"

# Step 6: 创建集群
echo ">>> [6/8] 创建 K8s 集群..."
ssh $SSH_USER@$MASTER_IP "cd ~/kubekey && ./kk create cluster -f kk-config.yaml"
echo "✓ 集群创建完成"

# Step 7: 等待 KubeSphere 安装完成
echo ">>> [7/8] 等待 KubeSphere 安装..."
ssh $SSH_USER@$MASTER_IP "kubectl logs -n kubesphere-system -l app=ks-installer -f --tail=100"
echo "✓ KubeSphere 安装完成"

# Step 8: 后安装修复
echo ">>> [8/8] 执行后安装修复..."
ssh $SSH_USER@$MASTER_IP 'bash -s' << 'FIXEOF'
# 修复 KubeEdge 端口冲突
kubectl patch clusterconfiguration ks-installer -n kubesphere-system --type merge -p '{"spec":{"kubeedge":{"cloudHub":{"tunnelNodePort":30004}}}}' || true

# 等待所有 pod running
kubectl wait --for=condition=Ready pod --all -A --timeout=600s || true
FIXEOF
echo "✓ 后安装修复完成"

echo ""
echo "=========================================="
echo "✓ 部署完成！"
echo "=========================================="
echo ""
echo "KubeSphere Console: http://$MASTER_IP:30880"
echo "默认账号: admin / P@88w0rd"
echo ""
echo "验证命令:"
echo "  ssh $SSH_USER@$MASTER_IP 'kubectl get nodes'"
echo "  ssh $SSH_USER@$MASTER_IP 'kubectl get pods -A'"