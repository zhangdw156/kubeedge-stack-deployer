# K8s + KubeSphere + KubeEdge Troubleshooting Guide

## Key Lessons Learned

### Why One-Shot Deployment Matters

**Problem**: Using separate helm+kubectl deployment instead of `kk create cluster`

**Symptoms**:
- Prometheus PVC stuck in Pending status
- StorageClass provisioning timeout after 120 seconds
- openebs-hostpath helper pod not configured
- `/var/openebs/local/` directory missing or wrong permissions

**Root Cause**:
- KubeKey automatically configures openebs SSH helper pod
- KubeKey creates PV directories with correct permissions
- KubeKey handles all dependency ordering
- Manual deployment skips these critical configurations

**Solution**:
```bash
# Correct approach: One-shot deployment
./kk create cluster -f inventory.yaml -f cluster-config.yaml

# DO NOT use separate approach:
# helm install ks-installer ...  ❌
# kubectl apply -f manifests ...  ❌
```

---

## Common Issues

### 1. ImagePullBackOff

**Symptoms**:
- Pods stuck in ImagePullBackOff
- Logs show: "failed to pull image... dial tcp xxx:443: i/o timeout"

**Cause**: China network cannot access docker.io/registry.k8s.io directly

**Solution**:
```bash
# 1. Pull from mirror
sudo crictl pull registry.cn-hangzhou.aliyuncs.com/google_containers/pause:3.9

# 2. Tag to original name
sudo ctr -n k8s.io images tag registry.cn-hangzhou.aliyuncs.com/google_containers/pause:3.9 registry.k8s.io/pause:3.9

# 3. Patch imagePullPolicy
kubectl patch deployment <name> -n <namespace> -p '{"spec":{"template":{"spec":{"containers":[{"name":"<container>","imagePullPolicy":"IfNotPresent"}]}}}}'
```

**Prevention**: Pull all images BEFORE running `kk create cluster`

---

### 2. IPv6 Binding Errors

**Symptoms**:
- etcd pods fail to start
- alertmanager pods fail to bind
- Error: "bind: address already in use" for IPv6 addresses

**Cause**: Kubernetes tries to bind to IPv6 addresses when IPv6 is enabled

**Solution**:
```bash
# Disable IPv6 on all nodes BEFORE cluster creation
for ip in <MASTER_IP> <NODE1_IP> <NODE2_IP>; do
  ssh <user>@$ip 'sudo sysctl -w net.ipv6.conf.all.disable_ipv6=1'
  ssh <user>@$ip 'sudo sysctl -w net.ipv6.conf.lo.disable_ipv6=1'
  ssh <user>@$ip 'echo "net.ipv6.conf.all.disable_ipv6=1" | sudo tee /etc/sysctl.d/99-kubernetes.conf'
  ssh <user>@$ip 'echo "net.ipv6.conf.lo.disable_ipv6=1" | sudo tee -a /etc/sysctl.d/99-kubernetes.conf'
done
```

---

### 3. KubeEdge Port Conflict

**Symptoms**:
- cloudcore helm release status: failed
- Error: "Service 'cloudcore' is invalid: spec.ports[4].nodePort: Invalid value: 30003: provided port is already allocated"

**Cause**: tunnelNodePort and cloudstreamNodePort both default to 30003

**Solution**:
```bash
# Patch before enabling KubeEdge or after failure
kubectl patch clusterconfiguration ks-installer -n kubesphere-system --type merge -p '{"spec":{"edgeruntime":{"kubeedge":{"cloudCore":{"service":{"tunnelNodePort":"30004"}}}}}}'

# If already failed, delete helm release and restart
kubectl delete secret -n kubeedge sh.helm.release.v1.cloudcore.v*
kubectl delete pod -n kubesphere-system ks-installer --force --grace-period=0
```

---

### 4. ks-console API URL Error

**Symptoms**:
- KubeSphere console accessible but login fails
- Browser shows: "Failed to fetch ks-apiserver" or network errors
- Frontend requests go to internal DNS name `ks-apiserver`

**Cause**: ks-console backend uses internal DNS `ks-apiserver` for API calls, which is not accessible from outside cluster. The main config.yaml in container image has hardcoded `url: http://ks-apiserver`.

**Solution**:
```bash
# 1. Create external ks-apiserver NodePort service first
kubectl apply -f - <<EOF
apiVersion: v1
kind: Service
metadata:
  name: ks-apiserver-external
  namespace: kubesphere-system
spec:
  type: NodePort
  ports:
  - port: 80
    targetPort: 9090
    nodePort: 30869
  selector:
    app: ks-apiserver
EOF

# 2. Modify ks-console-config ConfigMap (NOT kubesphere-config)
# The apiServer must be under server: section, NOT client:
kubectl apply -f - <<EOF
apiVersion: v1
kind: ConfigMap
metadata:
  name: ks-console-config
  namespace: kubesphere-system
data:
  local_config.yaml: |
    server:
      http:
        hostname: localhost
        port: 8000
        static:
          production:
            /public: server/public
            /assets: dist/assets
            /dist: dist
      redis:
        port: 6379
        host: redis.kubesphere-system.svc
      redisTimeout: 5000
      sessionTimeout: 7200000
      apiServer:
        url: http://<MASTER_IP>:30869
        wsUrl: ws://<MASTER_IP>:30869
        clientID: kubesphere
        clientSecret: kubesphere
    client:
      version:
        kubesphere: v3.4.1
        kubernetes: v1.28.0
        openpitrix: v3.4.1
      enableKubeConfig: true
    defaultClusterName: default
EOF

# 3. Restart ks-console to apply new config
kubectl rollout restart deployment ks-console -n kubesphere-system

# 4. Verify config inside pod
kubectl exec -n kubesphere-system deployment/ks-console -- cat /opt/kubesphere/console/server/local_config.yaml | grep -A4 "apiServer:"
# Should show: url: http://<MASTER_IP>:30869

# 5. Verify console accessible
curl -s http://<MASTER_IP>:30880/login | head -10
curl -s http://<MASTER_IP>:30869/healthz
# Should return: "ok"
```

**Key Points**:
- ConfigMap `ks-console-config` mounts to `/opt/kubesphere/console/server/local_config.yaml`
- The `apiServer` must be under `server:` section (same as in config.yaml)
- The external service `ks-apiserver-external` uses NodePort 30869
- Console frontend loads config from backend via `window.globals` JSON

---

### 5. Prometheus PVC Pending

**Symptoms**:
- prometheus-k8s-0/1 pods stuck in Pending
- PVC status: Pending, "waiting for first consumer"
- Provisioner timeout after 120 seconds

**Cause**: openebs-hostpath helper pod not configured (separate deployment)

**Root Cause Analysis**:
- KubeKey's `kk create cluster` auto-configures openebs SSH helper pod
- Manual deployment (helm+kubectl) skips this configuration
- openebs-hostpath needs SSH access to create PV directories
- Without helper pod, provisioner cannot create PV

**Solution A (Recommended)**: Use `kk create cluster` for proper configuration

**Solution B (Manual PV Creation)**:
```bash
# 1. Create local-storage StorageClass
kubectl apply -f - <<EOF
apiVersion: storage.k8s.io/v1
kind: StorageClass
metadata:
  name: local-storage
provisioner: kubernetes.io/no-provisioner
volumeBindingMode: WaitForFirstConsumer
EOF

# 2. Create directories on worker nodes
for node in node1 node2; do
  ssh <user>@$node 'sudo mkdir -p /datas/prometheus-data && sudo chmod 777 /datas/prometheus-data'
done

# 3. Create PVs (one per replica)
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

# 4. Delete and recreate Prometheus CR
kubectl delete prometheus k8s -n kubesphere-monitoring-system --force --grace-period=0
kubectl delete pvc prometheus-k8s-db-prometheus-k8s-0 prometheus-k8s-db-prometheus-k8s-1 -n kubesphere-monitoring-system --force --grace-period=0

kubectl apply -f - <<EOF
apiVersion: monitoring.coreos.com/v1
kind: Prometheus
metadata:
  name: k8s
  namespace: kubesphere-monitoring-system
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

**Verification**:
```bash
kubectl get pv | grep prometheus
# Should show Bound status

kubectl get pvc -n kubesphere-monitoring-system | grep prometheus
# Should show Bound status

kubectl get pods -n kubesphere-monitoring-system -l app.kubernetes.io/name=prometheus
# Should show Running status
```

---

### 6. CNI Plugin Not Initialized

**Symptoms**:
- Worker nodes show NotReady
- Error: "cni plugin not initialized"
- NetworkReady=false

**Cause**: Calico CNI images not pulled/tagged on worker nodes

**Solution**:
```bash
# Pull Calico images on all nodes BEFORE joining
for img in cni node kube-controllers typha pod2daemon-flexvol csi node-driver-registrar; do
  sudo crictl pull docker.m.daocloud.io/calico/$img:v3.28.5
  sudo ctr -n k8s.io images tag docker.m.daocloud.io/calico/$img:v3.28.5 docker.io/calico/$img:v3.28.5
done

# Also pull pause image
sudo crictl pull registry.cn-hangzhou.aliyuncs.com/google_containers/pause:3.9
sudo ctr -n k8s.io images tag registry.cn-hangzhou.aliyuncs.com/google_containers/pause:3.9 registry.k8s.io/pause:3.9
```

---

### 7. snapshot-controller ImagePullBackOff

**Symptoms**:
- snapshot-controller-0 pod in ImagePullBackOff
- Error: "failed to pull image csiplugin/snapshot-controller:v4.0.0"

**Cause**: Image uses non-standard registry (csiplugin) not blocked in China, but mirror available

**Solution**:
```bash
# Pull from KubeSphere mirror
for ip in <MASTER_IP> <NODE1_IP> <NODE2_IP>; do
  ssh <user>@$ip '
    sudo crictl pull registry.cn-beijing.aliyuncs.com/kubesphereio/snapshot-controller:v4.0.0
    sudo ctr -n k8s.io images tag registry.cn-beijing.aliyuncs.com/kubesphereio/snapshot-controller:v4.0.0 docker.io/csiplugin/snapshot-controller:v4.0.0
  '
done

# Restart pod
kubectl delete pod snapshot-controller-0 -n kube-system --force --grace-period=0
```

**Symptoms**:
- `kubeadm join` fails
- Error: "Port 10250 is in use" or "CRI not running"

**Cause**: Previous cluster remnants, containerd stopped

**Solution**:
```bash
# Reset node completely
ssh <user>@<node_ip> 'sudo kubeadm reset -f'
ssh <user>@<node_ip> 'sudo rm -rf /etc/kubernetes/pki /etc/cni/net.d'
ssh <user>@<node_ip> 'sudo iptables -F && sudo iptables -t nat -F'
ssh <user>@<node_ip> 'sudo systemctl restart containerd'

# Add hosts entry for load balancer
ssh <user>@<node_ip> 'echo "<MASTER_IP> lb.kubesphere.local" | sudo tee -a /etc/hosts'

# Rejoin
ssh <user>@<node_ip> 'sudo kubeadm join lb.kubesphere.local:6443 --token <token> --discovery-token-ca-cert-hash <hash>'
```

---

## Deployment Checklist

### Before Cluster Creation

1. ✅ Disable IPv6 on all nodes
2. ✅ Pull all required images from mirrors
3. ✅ Tag images to original names in `k8s.io` namespace
4. ✅ Verify SSH connectivity and sudo NOPASSWD
5. ✅ Add `lb.kubesphere.local` to `/etc/hosts` on all nodes

### During Deployment

1. ✅ Use `kk create cluster -f inventory.yaml -f cluster-config.yaml`
2. ✅ Wait for completion (15-20 minutes)
3. ✅ Do NOT interrupt or apply separate manifests

### After Deployment

1. ✅ Verify all nodes Ready: `kubectl get nodes`
2. ✅ Verify pods Running: `kubectl get pods -A`
3. ✅ Apply post-install fixes if needed
4. ✅ Verify KubeSphere console access

---

## Key Configuration Differences

| Aspect | KubeKey v2 (old) | KubeKey v4 (current) |
|--------|-----------------|---------------------|
| API Version | `kubekey.kubesphere.io/v2` | `kubekey.kubesphere.io/v1` |
| Config Files | Single `kk-config.yaml` | `inventory.yaml` + `cluster-config.yaml` |
| Host Format | Inline YAML | Nested connector spec |
| Groups | `roleGroups` | `groups` hierarchy |
| Kind | `Cluster` | `Inventory` + `Config` |

---

## Quick Reference

### Image Pull Commands

```bash
# K8s images
sudo crictl pull registry.cn-hangzhou.aliyuncs.com/google_containers/<image>:<tag>
sudo ctr -n k8s.io images tag registry.cn-hangzhou.aliyuncs.com/google_containers/<image>:<tag> registry.k8s.io/<image>:<tag>

# Calico images
sudo crictl pull docker.m.daocloud.io/calico/<image>:v3.28.5
sudo ctr -n k8s.io images tag docker.m.daocloud.io/calico/<image>:v3.28.5 docker.io/calico/<image>:v3.28.5

# KubeSphere images
sudo crictl pull registry.cn-beijing.aliyuncs.com/kubesphereio/<image>:v3.4.1
sudo ctr -n k8s.io images tag registry.cn-beijing.aliyuncs.com/kubesphereio/<image>:v3.4.1 docker.io/kubesphere/<image>:v3.4.1
```

### Verification Commands

```bash
# Check cluster
kubectl get nodes
kubectl get pods -A --field-selector=status.phase!=Running

# Check KubeSphere
kubectl get pods -n kubesphere-system
kubectl logs -n kubesphere-system ks-installer -f

# Check KubeEdge
kubectl get pods -n kubeedge
kubectl get svc -n kubeedge

# Check Storage
kubectl get sc
kubectl get pv
kubectl get pvc -A
```