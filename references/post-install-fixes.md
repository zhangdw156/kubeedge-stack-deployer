# Post-Install Fixes

After `kk create cluster` completes, several fixes may be required.

## 1. KubeEdge Port Conflict Fix

**Problem**: `cloudstreamNodePort` and `tunnelNodePort` both default to 30003, causing helm release failure.

**Symptoms**:
```
Error: Service "cloudcore" is invalid: spec.ports[4].nodePort: Invalid value: 30003: provided port is already allocated
```

**Solution**:
```bash
# Patch ClusterConfiguration BEFORE enabling KubeEdge
kubectl patch clusterconfiguration ks-installer -n kubesphere-system --type merge -p '{"spec":{"edgeruntime":{"kubeedge":{"cloudCore":{"service":{"tunnelNodePort":"30004"}}}}}}'

# If already failed, cleanup and retry
helm uninstall cloudcore -n kubeedge 2>/dev/null || true
kubectl delete secret -n kubeedge sh.helm.release.v1.cloudcore.* 2>/dev/null || true
kubectl delete pod -n kubesphere-system ks-installer --force --grace-period=0
```

## 2. Image Pull Policy Fix - CRITICAL

**Problem**: Deployments use `imagePullPolicy: Always`, causing repeated attempts to pull from docker.io (blocked in China).

**Solution**:
```bash
# Patch all KubeSphere core deployments
kubectl patch deployment ks-apiserver -n kubesphere-system -p '{"spec":{"template":{"spec":{"containers":[{"name":"ks-apiserver","imagePullPolicy":"IfNotPresent"}]}}}}'
kubectl patch deployment ks-console -n kubesphere-system -p '{"spec":{"template":{"spec":{"containers":[{"name":"ks-console","imagePullPolicy":"IfNotPresent"}]}}}}'
kubectl patch deployment ks-controller-manager -n kubesphere-system -p '{"spec":{"template":{"spec":{"containers":[{"name":"ks-controller-manager","imagePullPolicy":"IfNotPresent"}]}}}}'
kubectl patch deployment kubectl-admin -n kubesphere-controls-system -p '{"spec":{"template":{"spec":{"containers":[{"name":"kubectl","imagePullPolicy":"IfNotPresent"}]}}}}'
```

**Note**: This fix is required AFTER images are pre-pulled and tagged in k8s.io namespace.

## 3. ks-console API URL Fix

**Problem**: ks-console frontend runs in browser, cannot resolve Kubernetes internal DNS name `ks-apiserver`. The container's built-in `config.yaml` has hardcoded `url: http://ks-apiserver`.

**Symptoms**:
- KubeSphere console accessible at http://<IP>:30880
- Login fails with network error
- Browser tries to connect to `ks-apiserver` (not resolved)

**Solution**:
```bash
# 1. Create external ks-apiserver NodePort service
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
```

Replace `<MASTER_IP>` with actual master node IP (e.g., 192.168.1.221).

**Key Points**:
- ConfigMap `ks-console-config` mounts to `/opt/kubesphere/console/server/local_config.yaml`
- The `apiServer` must be under `server:` section (same level as redis/http)
- This overrides the hardcoded internal DNS in container's `config.yaml`

## 4. Prometheus Storage Fix

**Problem**: Prometheus PVC stuck in Pending due to StorageClass issues.

**Note**: If using `kk create cluster`, this should be auto-configured. Only needed for manual deployment.

**Solution A (Recommended)**: Use `kk create cluster` for proper openebs-hostpath configuration.

**Solution B (Manual PV)**:
```bash
# Create directory on target node
sudo mkdir -p /datas/local-storage/prometheus-0
sudo chmod 777 /datas/local-storage/prometheus-0

# Create PV
kubectl apply -f - <<EOF
apiVersion: v1
kind: PersistentVolume
metadata:
  name: prometheus-pv-0
spec:
  capacity:
    storage: 20Gi
  accessModes:
  - ReadWriteOnce
  storageClassName: local-storage
  local:
    path: /datas/local-storage/prometheus-0
  nodeAffinity:
    required:
      nodeSelectorTerms:
      - matchExpressions:
        - key: kubernetes.io/hostname
          operator: In
          values:
          - node1
EOF
```

## 5. Alertmanager IPv6 Issue

**Problem**: Alertmanager cluster mode fails due to IPv6 localhost binding.

**Solution**:
```bash
# Ensure IPv6 disabled (run BEFORE cluster creation)
for ip in <NODE_IPS>; do
  ssh <user>@$ip 'sudo sysctl -w net.ipv6.conf.all.disable_ipv6=1'
  ssh <user>@$ip 'echo "net.ipv6.conf.all.disable_ipv6=1" | sudo tee /etc/sysctl.d/99-kubernetes.conf'
done

# If already deployed and failing, reduce replicas
kubectl patch alertmanager main -n kubesphere-monitoring-system --type merge -p '{"spec":{"replicas":1}}'
```

## Execution Order

1. Wait for ks-installer pod to complete (check logs)
2. Apply imagePullPolicy fixes (if using China mirrors)
3. Apply KubeEdge port fix (before or after first failure)
4. Wait for pods to stabilize
5. Apply ks-console API fix
6. Verify all pods Running

## Verification

```bash
# Check all pods
kubectl get pods -A | grep -v Running

# Check nodes
kubectl get nodes

# Check KubeSphere console
kubectl get svc ks-console -n kubesphere-system
# Access: http://<MASTER_IP>:30880

# Check KubeEdge
kubectl get pods -n kubeedge
kubectl get svc -n kubeedge
```