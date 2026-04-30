---
name: kubeedge-stack-deployer
description: Deploy Kubernetes + KubeSphere + KubeEdge clusters on Ubuntu servers. Use this skill when the user wants to set up a new K8s cluster, deploy KubeSphere, enable KubeEdge, or asks about cluster deployment automation. Works with pre-configured SSH and sudo NOPASSWD.
---

# K8s + KubeSphere + KubeEdge Cluster Deployer

This skill automates deployment of Kubernetes (v1.28.0) + KubeSphere (v3.4.1) + KubeEdge (v1.13.0) on Ubuntu 24.04 servers.

## ⚠️ Critical Requirements

**IMPORTANT: Always use `kk create cluster` for one-shot deployment. DO NOT use separate helm+kubectl approach.**

Why:
- KubeKey automatically configures StorageClass, PV directories, and helper pods
- KubeKey handles all dependency ordering correctly
- Separate deployment (helm + kubectl) leads to PVC provisioning failures and missing configurations

## When to Use

Use this skill when:
- User wants to deploy a new Kubernetes cluster
- User mentions KubeSphere or KubeEdge installation
- User has fresh Ubuntu servers and needs cluster setup
- User asks about automating cluster deployment

## Prerequisites (User Must Provide)

Before invoking this skill, ensure:
1. **Ubuntu 24.04** servers ready
2. **SSH passwordless login** configured between all nodes
3. **sudo NOPASSWD** configured for SSH user
4. Network connectivity between nodes

## Input Collection

Ask user for:
- Node IPs (e.g., master: 192.168.1.221, node1: 192.168.1.222, node2: 192.168.1.223)
- SSH username (default: gstria)
- Node names (default: master, node1, node2...)

## Deployment Workflow

### Step 1: Download Release Package

Download from GitHub or Gitee (China mirror):

```bash
# GitHub
wget https://github.com/zhangdw156/k8s-deploy-packages/releases/download/v2026.04/k8s-deploy-v2026.04.tar.gz

# Gitee (China - faster)
wget https://gitee.com/zhangdw156/k8s-deploy-packages/releases/download/v2026.04/k8s-deploy-v2026.04.tar.gz

tar -xzf k8s-deploy-v2026.04.tar.gz
```

### Step 2: Pre-flight Checks

```bash
# Check SSH
ssh <user>@<node_ip> "echo OK"

# Check sudo
ssh <user>@<node_ip> "sudo -n whoami"
```

### Step 3: Disable IPv6 (All Nodes) - CRITICAL

**Required for China network environment - prevents etcd/alertmanager binding failures:**

```bash
for ip in <MASTER_IP> <NODE1_IP> <NODE2_IP>; do
  ssh <user>@$ip 'sudo sysctl -w net.ipv6.conf.all.disable_ipv6=1'
  ssh <user>@$ip 'sudo sysctl -w net.ipv6.conf.lo.disable_ipv6=1'
  ssh <user>@$ip 'echo "net.ipv6.conf.all.disable_ipv6=1" | sudo tee /etc/sysctl.d/99-kubernetes.conf'
  ssh <user>@$ip 'echo "net.ipv6.conf.lo.disable_ipv6=1" | sudo tee -a /etc/sysctl.d/99-kubernetes.conf'
  ssh <user>@$ip 'sudo sysctl -p /etc/sysctl.d/99-kubernetes.conf'
done
```

### Step 4: Prepare KubeKey on Master

```bash
ssh <user>@<master_ip> "mkdir -p ~/kubekey"
scp kubekey-v4.0.4-linux-amd64.tar.gz <user>@<master_ip>:~/kubekey/
ssh <user>@<master_ip> "cd ~/kubekey && tar -xzf kubekey-v4.0.4-linux-amd64.tar.gz && chmod +x kk"
```

### Step 5: Pull Images on All Nodes - REQUIRED BEFORE CLUSTER CREATION

**Images must be pulled BEFORE running kk create cluster (China network environment):**

Read `references/image-pull-guide.md` for detailed instructions.

Key mirrors:
- K8s images: `registry.cn-hangzhou.aliyuncs.com/google_containers/`
- Calico images: `docker.m.daocloud.io/calico/`
- KubeSphere/KubeEdge: `registry.cn-beijing.aliyuncs.com/kubesphereio/`

After pulling, tag to original names:
```bash
sudo crictl pull <mirror_image>
sudo ctr -n k8s.io images tag <mirror_image> <original_image>
```

Example:
```bash
sudo crictl pull registry.cn-hangzhou.aliyuncs.com/google_containers/pause:3.9
sudo ctr -n k8s.io images tag registry.cn-hangzhou.aliyuncs.com/google_containers/pause:3.9 registry.k8s.io/pause:3.9
```

### Step 6: Generate Configuration Files

**Use KubeKey v4 format (inventory.yaml + cluster-config.yaml):**

```bash
# Generate inventory.yaml
sed -e "s/<MASTER_IP>/<actual_master_ip>/g" \
    -e "s/<NODE1_IP>/<actual_node1_ip>/g" \
    -e "s/<NODE2_IP>/<actual_node2_ip>/g" \
    -e "s/<SSH_USER>/<ssh_user>/g" \
    inventory-template.yaml > inventory.yaml

# Generate cluster-config.yaml
sed -e "s/<MASTER_IP>/<actual_master_ip>/g" \
    cluster-config-template.yaml > cluster-config.yaml
```

### Step 7: Create Cluster - ONE COMMAND

```bash
ssh <user>@<master_ip> "cd ~/kubekey && ./kk create cluster -f inventory.yaml -f cluster-config.yaml"
```

Wait for completion (~15-20 minutes).

**This single command handles:**
- Kubernetes cluster creation
- Calico CNI installation
- StorageClass and PV configuration
- KubeSphere installation (if configured)
- KubeEdge installation (if configured)

### Step 8: Post-Install Fixes

**Critical fixes required after installation:**

Read `references/post-install-fixes.md` for details.

Key fixes:
1. **KubeEdge port conflict** - tunnelNodePort must be 30004 (not 30003)
2. **imagePullPolicy** - patch deployments to IfNotPresent for China mirrors (CRITICAL)
3. **Prometheus PVC** - create local PV before enabling monitoring
4. **ks-console API URL** - use external IP instead of internal DNS
5. **snapshot-controller** - pull image from mirror and tag

### Step 9: Verify Cluster

```bash
ssh <user>@<master_ip> "kubectl get nodes"
ssh <user>@<master_ip> "kubectl get pods -A"
```

All pods should be Running.

## Key Lessons Learned

### Why One-Shot Deployment Matters

| Aspect | kk create cluster (✅) | helm+kubectl (❌) |
|--------|------------------------|-------------------|
| StorageClass | Auto-configured | Missing helper pod |
| PV directories | Auto-created with permissions | Manual, often incomplete |
| Dependency order | Correct | User must manage |
| KubeEdge ports | Auto-configured | Manual patching needed |
| imagePullPolicy | Not needed (images pre-pulled) | Must patch every deployment |

### Common Pitfalls

1. **StorageClass Provisioning Timeout**
   - Cause: openebs-hostpath needs SSH helper pod
   - Solution: Use kk create cluster (auto-configured)

2. **PVC Pending Forever**
   - Cause: `/var/openebs/local/` not created or wrong permissions
   - Solution: kk create cluster handles this automatically

3. **ImagePullBackOff on ks-* pods**
   - Cause: imagePullPolicy=Always tries docker.io
   - Solution: Patch to IfNotPresent AFTER images are pre-pulled

4. **KubeEdge tunnelNodePort conflict**
   - Cause: cloudstreamNodePort and tunnelNodePort both default to 30003
   - Solution: Set tunnelNodePort to 30004 in ClusterConfiguration

5. **ks-console API URL error**
   - Cause: Frontend tries internal DNS `ks-apiserver`
   - Solution: Patch `ks-console-config` ConfigMap with external IP (under `server:` section)

## Access Information

After successful deployment:
- **KubeSphere Console**: http://<MASTER_IP>:30880
- **Login**: admin / P@88w0rd (user should change password)
- **K8s API**: https://<MASTER_IP>:6443
- **KubeEdge CloudHub**: <MASTER_IP>:30000-30004

## Prometheus PVC Fix - CRITICAL

**If using manual deployment (not `kk create cluster`), Prometheus PVC will stuck in Pending.**

**Solution**: Create local PVs manually before Prometheus starts:

```bash
# 1. Create StorageClass
kubectl apply -f - <<EOF
apiVersion: storage.k8s.io/v1
kind: StorageClass
metadata:
  name: local-storage
provisioner: kubernetes.io/no-provisioner
volumeBindingMode: WaitForFirstConsumer
EOF

# 2. Create directories on worker nodes
ssh <user>@node1 'sudo mkdir -p /datas/prometheus-data && sudo chmod 777 /datas/prometheus-data'
ssh <user>@node2 'sudo mkdir -p /datas/prometheus-data && sudo chmod 777 /datas/prometheus-data'

# 3. Create PVs
kubectl apply -f - <<EOF
apiVersion: v1
kind: PersistentVolume
metadata:
  name: prometheus-pv-node1
spec:
  capacity:
    storage: 20Gi
  volumeMode: Filesystem
  accessModes:
  - ReadWriteOnce
  persistentVolumeReclaimPolicy: Retain
  storageClassName: local-storage
  local:
    path: /datas/prometheus-data
  nodeAffinity:
    required:
      nodeSelectorTerms:
      - matchExpressions:
        - key: kubernetes.io/hostname
          operator: In
          values:
          - node1
---
apiVersion: v1
kind: PersistentVolume
metadata:
  name: prometheus-pv-node2
spec:
  capacity:
    storage: 20Gi
  volumeMode: Filesystem
  accessModes:
  - ReadWriteOnce
  persistentVolumeReclaimPolicy: Retain
  storageClassName: local-storage
  local:
    path: /datas/prometheus-data
  nodeAffinity:
    required:
      nodeSelectorTerms:
      - matchExpressions:
        - key: kubernetes.io/hostname
          operator: In
          values:
          - node2
EOF

# 4. Delete existing Prometheus CR and recreate with local-storage
kubectl delete prometheus k8s -n kubesphere-monitoring-system --force --grace-period=0
kubectl delete pvc prometheus-k8s-db-prometheus-k8s-0 prometheus-k8s-db-prometheus-k8s-1 -n kubesphere-monitoring-system --force --grace-period=0

kubectl apply -f - <<EOF
apiVersion: monitoring.coreos.com/v1
kind: Prometheus
metadata:
  name: k8s
  namespace: kubesphere-monitoring-system
  labels:
    app.kubernetes.io/name: prometheus
spec:
  replicas: 2
  image: prom/prometheus:v2.39.1
  storage:
    volumeClaimTemplate:
      spec:
        storageClassName: local-storage
        resources:
          requests:
            storage: 20Gi
  serviceAccountName: prometheus-k8s
EOF
```

**Note**: If using `kk create cluster`, this step is auto-configured by KubeKey.

## Troubleshooting

Read `references/troubleshooting.md` for common issues:
- Image pull failures
- IPv6 binding errors
- ks-console not accessible
- KubeEdge port conflicts
- Prometheus PVC pending
- StorageClass provisioning failures
- snapshot-controller ImagePullBackOff
- StorageClass provisioning failures

## Files in Release

| File | Purpose |
|------|---------|
| `kubekey-v4.0.4-linux-amd64.tar.gz` | KubeKey deployment tool (v4 format) |
| `images-manifest.json` | Mirror mappings for all images |
| `inventory-template.yaml` | KubeKey v4 inventory template |
| `cluster-config-template.yaml` | KubeKey v4 cluster configuration template |
| `sysctl-99-kubernetes.conf` | IPv6 disable config |
| `deploy.sh` | Full deployment script |
| `pull_images.sh` | Image pull helper |

## Notes

- **CRITICAL**: Always disable IPv6 before cluster creation
- **CRITICAL**: Pull images BEFORE running kk create cluster
- **CRITICAL**: Use `ctr -n k8s.io` namespace for image operations
- **CRITICAL**: Use `kk create cluster` one-shot deployment, NOT helm+kubectl
- Wait for ks-installer pod to complete before post-install fixes
- Check pod logs: `kubectl logs -n kubesphere-system <pod_name> -f`