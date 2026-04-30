# K8s + KubeSphere + KubeEdge Deployer Skill

Automate deployment of Kubernetes + KubeSphere + KubeEdge clusters.

## ⚠️ Important

**Must use `kk create cluster` one-shot deployment, NOT helm+kubectl separate approach.**

Reasons:
- KubeKey auto-configures StorageClass, PV directories, and helper pods
- KubeKey handles all dependency ordering correctly
- Separate deployment causes PVC provisioning failures and missing configurations

## Usage

After loading this Skill, tell opencode:

```
I want to deploy a K8s cluster with 3 Ubuntu 24.04 servers:
- master: 192.168.1.221
- node1: 192.168.1.222  
- node2: 192.168.1.223

SSH user is gstria, passwordless login and sudo NOPASSWD configured.
```

Skill will automatically execute:
1. Download deployment package from GitHub/Gitee
2. Pre-flight checks (SSH, sudo)
3. Disable IPv6 (all nodes)
4. Pull images (using domestic mirrors, tag in k8s.io namespace)
5. Generate KubeKey v4 configs (inventory.yaml + cluster-config.yaml)
6. Create cluster (`kk create cluster` one-shot deployment)
7. Post-install fixes (KubeEdge ports, imagePullPolicy etc)
8. Verify cluster

## File Structure

```
k8s-kubeedge-deployer/
├── SKILL.md                      # Main document (trigger instructions)
├── scripts/
│   ├── pre_check.sh             # Pre-flight check
│   ├── disable_ipv6.sh          # Disable IPv6
│   ├── pull_images.sh           # Pull images
│   └── deploy.sh                # One-shot deployment script
├── references/
│   ├── image-pull-guide.md      # Detailed image pull guide
│   ├── post-install-fixes.md    # Post-install fixes
│   └── troubleshooting.md       # Troubleshooting (key lessons learned)
└── assets/
    ├── images-manifest.json     # Image manifest (source→mirror mapping)
    ├── inventory-template.yaml  # KubeKey v4 Inventory template
    ├── cluster-config-template.yaml # KubeKey v4 cluster config template
    └── sysctl-99-kubernetes.conf # IPv6 config
```

## Key Configuration Files

### inventory-template.yaml (KubeKey v4)

Node inventory config, includes:
- SSH connection info
- IP addresses
- Role groups (control-plane, worker, etcd)

### cluster-config-template.yaml (KubeKey v4)

Cluster config, includes:
- Kubernetes version
- CNI config
- StorageClass config
- KubeSphere/KubeEdge config

### images-manifest.json

Image mapping table, includes:
- K8s core images → Aliyun mirror
- Calico images → DaoCloud mirror
- KubeSphere/KubeEdge images → Aliyun KubeSphere mirror

## Release Download URL

- GitHub: https://github.com/zhangdw156/k8s-deploy-packages/releases/download/v2026.04/k8s-deploy-v2026.04.tar.gz
- Gitee (China): https://gitee.com/zhangdw156/k8s-deploy-packages/releases/download/v2026.04/k8s-deploy-v2026.04.tar.gz

## Version Info

- Kubernetes: v1.28.0
- KubeSphere: v3.4.1
- KubeEdge: v1.13.0
- Calico: v3.28.5
- KubeKey: v4.0.4

## Key Lessons Learned

1. **Must use KubeKey v4 format** - v2 API deprecated
2. **Images must be pre-pulled and tagged** - in k8s.io namespace
3. **IPv6 must be disabled** - otherwise etcd/alertmanager binding fails
4. **KubeEdge port conflict** - tunnelNodePort change to 30004
5. **One-shot deployment** - `kk create cluster` includes all automation config
6. **Prometheus PVC** - manual deployment needs local-storage + local PV creation
7. **snapshot-controller** - needs pull from KubeSphere mirror and tag

See `references/troubleshooting.md` for details.

## Successful Deployment Verification (2026-04-30)

### Cluster Status
- **Nodes**: 3/3 Ready (v1.28.0)
- **Running Pods**: 39
- **KubeSphere**: ks-apiserver, ks-console, ks-controller-manager Running
- **KubeEdge**: cloudcore, edgeservice, iptables-manager Running
- **Prometheus**: 2 replicas Running (local-storage PV)
- **node-exporter**: 3/3 Running
- **Hadoop Ecosystem**: unaffected, all running

### Access URLs
- KubeSphere Console: http://192.168.1.221:30880
- K8s API: https://192.168.1.221:6443
- KubeEdge CloudHub: 192.168.1.221:30000-30004
- HDFS: hdfs://192.168.1.221:9000
- HBase: 192.168.1.221
- Kafka: 192.168.1.221:9092, 192.168.1.222:9092, 192.168.1.223:9092