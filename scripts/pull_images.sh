#!/bin/bash
# 镜像拉取脚本
# 从阿里云/DaoCloud镜像源拉取并重新打标签

set -e

# K8s 核心镜像
echo ">>> 拉取 Kubernetes 核心镜像..."
for img in kube-apiserver:v1.28.0 kube-controller-manager:v1.28.0 kube-proxy:v1.28.0 kube-scheduler:v1.28.0 coredns:v1.10.1 pause:3.9; do
    name=$(echo $img | cut -d: -f1)
    tag=$(echo $img | cut -d: -f2)
    
    if [[ "$name" == "coredns" ]]; then
        src="registry.cn-hangzhou.aliyuncs.com/google_containers/coredns:$tag"
        dst="registry.k8s.io/coredns/coredns:$tag"
    else
        src="registry.cn-hangzhou.aliyuncs.com/google_containers/$name:$tag"
        dst="registry.k8s.io/$name:$tag"
    fi
    
    echo "拉取: $src"
    sudo crictl pull $src || sudo docker pull $src
    
    echo "打标签: $dst"
    sudo ctr -n k8s.io images tag $src $dst || true
done

# Calico 镜像
echo ">>> 拉取 Calico 镜像..."
for img in cni:v3.28.5 kube-controllers:v3.28.5 node:v3.28.5; do
    name=$(echo $img | cut -d: -f1)
    tag=$(echo $img | cut -d: -f2)
    
    src="docker.m.daocloud.io/calico/$name:$tag"
    dst="docker.io/calico/$name:$tag"
    
    echo "拉取: $src"
    sudo crictl pull $src || sudo docker pull $src
    
    echo "打标签: $dst"
    sudo ctr -n k8s.io images tag $src $dst || true
done

# KubeSphere 镜像
echo ">>> 拉取 KubeSphere 镜像..."
for img in ks-apiserver:v3.4.1 ks-console:v3.4.1 ks-controller-manager:v3.4.1 ks-installer:v3.4.1; do
    name=$(echo $img | cut -d: -f1)
    tag=$(echo $img | cut -d: -f2)
    
    src="registry.cn-beijing.aliyuncs.com/kubesphereio/$name:$tag"
    dst="docker.io/kubesphere/$name:$tag"
    
    echo "拉取: $src"
    sudo crictl pull $src || sudo docker pull $src
    
    echo "打标签: $dst"
    sudo ctr -n k8s.io images tag $src $dst || true
done

# KubeEdge 镜像
echo ">>> 拉取 KubeEdge 镜像..."
for spec in "cloudcore:v1.13.0" "edgeservice:v0.3.0" "iptables-manager:v1.13.0"; do
    name=$(echo $spec | cut -d: -f1)
    tag=$(echo $spec | cut -d: -f2)
    
    src="registry.cn-beijing.aliyuncs.com/kubesphereio/$name:$tag"
    
    echo "拉取: $src"
    sudo crictl pull $src || sudo docker pull $src
done

# 监控镜像
echo ">>> 拉取监控组件镜像..."
for spec in \
    "prometheus:v2.39.1" \
    "prometheus-operator:v0.55.1" \
    "prometheus-config-reloader:v0.55.1" \
    "alertmanager:v0.23.0" \
    "node-exporter:v1.3.1" \
    "kube-state-metrics:v2.6.0" \
    "kube-rbac-proxy:v0.11.0" \
    "notification-manager:v2.3.0" \
    "notification-manager-operator:v2.3.0" \
    "notification-tenant-sidecar:v3.2.0" \
    "defaultbackend-amd64:1.4" \
    "snapshot-controller:v4.0.0" \
    "kubectl:v1.22.0"
do
    name=$(echo $spec | cut -d: -f1)
    tag=$(echo $spec | cut -d: -f2)
    
    src="registry.cn-beijing.aliyuncs.com/kubesphereio/$name:$tag"
    
    echo "拉取: $src"
    sudo crictl pull $src || sudo docker pull $src
done

echo "✓ 所有镜像拉取完成"