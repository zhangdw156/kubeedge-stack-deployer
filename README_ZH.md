# K8s + KubeSphere + KubeEdge Deployer Skill

自动化部署 Kubernetes + KubeSphere + KubeEdge 集群的 Skill。

## ⚠️ 重要说明

**必须使用 `kk create cluster` 一体化部署，不要使用 helm+kubectl 分离部署方式。**

原因：
- KubeKey 自动配置 StorageClass、PV 目录和 helper pod
- KubeKey 正确处理所有依赖顺序
- 分离部署会导致 PVC provision 失败、配置缺失等问题

## 使用方法

加载此 Skill 后，告诉 opencode：

```
我想部署一个 K8s 集群，有3台 Ubuntu 24.04 服务器：
- master: 192.168.1.221
- node1: 192.168.1.222  
- node2: 192.168.1.223

SSH 用户是 gstria，已配置免密登录和 sudo NOPASSWD。
```

Skill 会自动执行：
1. 从 GitHub/Gitee 下载部署包
2. 前置检查（SSH、sudo）
3. 禁用 IPv6（所有节点）
4. 拉取镜像（使用国内镜像源，在 k8s.io namespace tag）
5. 生成 KubeKey v4 配置（inventory.yaml + cluster-config.yaml）
6. 创建集群（`kk create cluster` 一体化部署）
7. 执行后安装修复（KubeEdge 端口、imagePullPolicy 等）
8. 验证集群

## 文件结构

```
k8s-kubeedge-deployer/
├── SKILL.md                      # 主文档（触发指令）
├── scripts/
│   ├── pre_check.sh             # 前置检查
│   ├── disable_ipv6.sh          # 禁用 IPv6
│   ├── pull_images.sh           # 拉取镜像
│   └── deploy.sh                # 一键部署脚本
├── references/
│   ├── image-pull-guide.md      # 镜像拉取详细指南
│   ├── post-install-fixes.md    # 安装后修复
│   └── troubleshooting.md       # 故障排查（关键经验教训）
└── assets/
    ├── images-manifest.json     # 镜像清单（源→镜像映射）
    ├── inventory-template.yaml  # KubeKey v4 Inventory 配置模板
    ├── cluster-config-template.yaml # KubeKey v4 集群配置模板
    └── sysctl-99-kubernetes.conf # IPv6 配置
```

## 关键配置文件说明

### inventory-template.yaml (KubeKey v4)

节点清单配置，包含：
- SSH 连接信息
- IP 地址
- 角色分组（control-plane, worker, etcd）

### cluster-config-template.yaml (KubeKey v4)

集群配置，包含：
- Kubernetes 版本
- CNI 配置
- StorageClass 配置
- KubeSphere/KubeEdge 配置

### images-manifest.json

镜像映射表，包含：
- K8s 核心镜像 → Aliyun 镜像
- Calico 镜像 → DaoCloud 镜像
- KubeSphere/KubeEdge 镜像 → Aliyun KubeSphere 镜像

## Release 下载地址

- GitHub: https://github.com/zhangdw156/k8s-deploy-packages/releases/download/v2026.04/k8s-deploy-v2026.04.tar.gz
- Gitee (国内): https://gitee.com/zhangdw156/k8s-deploy-packages/releases/download/v2026.04/k8s-deploy-v2026.04.tar.gz

## 版本信息

- Kubernetes: v1.28.0
- KubeSphere: v3.4.1
- KubeEdge: v1.13.0
- Calico: v3.28.5
- KubeKey: v4.0.4

## 关键经验教训

1. **必须使用 KubeKey v4 格式** - v2 API 已废弃
2. **镜像必须预拉取并 tag** - 在 k8s.io namespace
3. **IPv6 必须禁用** - 否则 etcd/alertmanager 绑定失败
4. **KubeEdge 端口冲突** - tunnelNodePort 改为 30004
5. **一体化部署** - `kk create cluster` 包含所有自动化配置
6. **Prometheus PVC** - 手动部署需要创建 local-storage + local PV
7. **snapshot-controller** - 需要从 KubeSphere 镜像拉取并 tag

详见 `references/troubleshooting.md`

## 成功部署验证 (2026-04-30)

### 集群状态
- **Nodes**: 3/3 Ready (v1.28.0)
- **Running Pods**: 39
- **KubeSphere**: ks-apiserver、ks-console、ks-controller-manager Running
- **KubeEdge**: cloudcore、edgeservice、iptables-manager Running
- **Prometheus**: 2 replicas Running (local-storage PV)
- **node-exporter**: 3/3 Running
- **Hadoop 生态**: 未受影响，全部运行

### 访问地址
- KubeSphere Console: http://192.168.1.221:30880
- K8s API: https://192.168.1.221:6443
- KubeEdge CloudHub: 192.168.1.221:30000-30004
- HDFS: hdfs://192.168.1.221:9000
- HBase: 192.168.1.221
- Kafka: 192.168.1.221:9092, 192.168.1.222:9092, 192.168.1.223:9092