# Image Pull Guide

Images must be pulled from China-accessible mirrors BEFORE running `kk create cluster`.

## Mirror Sources

| Original Registry | Mirror Registry |
|-------------------|-----------------|
| registry.k8s.io | registry.cn-hangzhou.aliyuncs.com/google_containers |
| docker.io/calico | docker.m.daocloud.io/calico |
| docker.io/kubesphere | registry.cn-beijing.aliyuncs.com/kubesphereio |
| kubeedge | registry.cn-beijing.aliyuncs.com/kubesphereio |

## Pull Workflow

### 1. Pull from Mirror

```bash
sudo crictl pull <mirror_url>
# OR
sudo docker pull <mirror_url>
```

### 2. Tag to Original Name

```bash
sudo ctr -n k8s.io images tag <mirror_url> <original_url>
```

## K8s Core Images (v1.28.0)

```bash
for img in kube-apiserver:v1.28.0 kube-controller-manager:v1.28.0 kube-proxy:v1.28.0 kube-scheduler:v1.28.0; do
    mirror="registry.cn-hangzhou.aliyuncs.com/google_containers/$img"
    original="registry.k8s.io/$img"
    
    sudo crictl pull $mirror
    sudo ctr -n k8s.io images tag $mirror $original
done

# coredns (different path)
sudo crictl pull registry.cn-hangzhou.aliyuncs.com/google_containers/coredns:v1.10.1
sudo ctr -n k8s.io images tag registry.cn-hangzhou.aliyuncs.com/google_containers/coredns:v1.10.1 registry.k8s.io/coredns/coredns:v1.10.1

# pause
sudo crictl pull registry.cn-hangzhou.aliyuncs.com/google_containers/pause:3.9
sudo ctr -n k8s.io images tag registry.cn-hangzhou.aliyuncs.com/google_containers/pause:3.9 registry.k8s.io/pause:3.9
```

## Calico Images (v3.28.5)

```bash
for img in cni:v3.28.5 kube-controllers:v3.28.5 node:v3.28.5; do
    name=$(echo $img | cut -d: -f1)
    tag=$(echo $img | cut -d: -f2)
    
    mirror="docker.m.daocloud.io/calico/$name:$tag"
    original="docker.io/calico/$name:$tag"
    
    sudo crictl pull $mirror
    sudo ctr -n k8s.io images tag $mirror $original
done
```

## KubeSphere Images (v3.4.1)

```bash
for img in ks-apiserver:v3.4.1 ks-console:v3.4.1 ks-controller-manager:v3.4.1 ks-installer:v3.4.1; do
    name=$(echo $img | cut -d: -f1)
    tag=$(echo $img | cut -d: -f2)
    
    mirror="registry.cn-beijing.aliyuncs.com/kubesphereio/$name:$tag"
    original="docker.io/kubesphere/$name:$tag"
    
    sudo crictl pull $mirror
    sudo ctr -n k8s.io images tag $mirror $original
done

# kubectl (use v1.22.0 tag)
sudo crictl pull registry.cn-beijing.aliyuncs.com/kubesphereio/kubectl:v1.22.0
sudo ctr -n k8s.io images tag registry.cn-beijing.aliyuncs.com/kubesphereio/kubectl:v1.22.0 docker.io/kubesphere/kubectl:latest
```

## KubeEdge Images (v1.13.0)

```bash
sudo crictl pull registry.cn-beijing.aliyuncs.com/kubesphereio/cloudcore:v1.13.0
sudo crictl pull registry.cn-beijing.aliyuncs.com/kubesphereio/edgeservice:v0.3.0
sudo crictl pull registry.cn-beijing.aliyuncs.com/kubesphereio/iptables-manager:v1.13.0
```

## Monitoring Images

```bash
for img in prometheus:v2.39.1 prometheus-operator:v0.55.1 prometheus-config-reloader:v0.55.1 alertmanager:v0.23.0 node-exporter:v1.3.1 kube-state-metrics:v2.6.0 kube-rbac-proxy:v0.11.0 notification-manager:v2.3.0 notification-manager-operator:v2.3.0 notification-tenant-sidecar:v3.2.0 defaultbackend-amd64:1.4 snapshot-controller:v4.0.0; do
    name=$(echo $img | cut -d: -f1)
    tag=$(echo $img | cut -d: -f2)
    
    mirror="registry.cn-beijing.aliyuncs.com/kubesphereio/$name:$tag"
    
    sudo crictl pull $mirror
done
```

## Verify Images

```bash
sudo crictl images
```

Should see all images with both mirror and original tags.

## Important Notes

1. Always use `ctr -n k8s.io` namespace (KubeKey uses this namespace)
2. Pull on ALL nodes (master + workers)
3. Do this BEFORE `kk create cluster`
4. If crictl fails, try docker pull then import to containerd