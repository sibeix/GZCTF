#!/bin/sh
set -eu
cd "$(dirname "$0")"
name=gzctf-kvm-devices
namespace=gzctf-challenges
policy=gzctf-kvm-by-tag

verify() {
    result=$(kubectl create --dry-run=server -o go-template='{{with index .spec.containers 0}}{{index .resources.limits "devic.es/kvm"}} {{index .resources.requests "devic.es/kvm"}} {{index .resources.limits "devic.es/tun"}} {{index .resources.requests "devic.es/tun"}} {{.securityContext.capabilities.add}} {{.resources.limits.memory}} {{len .ports}}{{end}}' -f - <<EOF
apiVersion: v1
kind: Pod
metadata:
  name: gzctf-kvm-check-$$
  namespace: $namespace
  labels:
    gzctf.gzti.me/ChallengeId: "46"
    gzctf.gzti.me/ResourceId: gzctf-kvm-check-$$
spec:
  automountServiceAccountToken: false
  restartPolicy: Never
  containers:
    - name: gzctf-kvm-check-$$
      image: "$1"
      ports: [{containerPort: 80}, {containerPort: 3389}]
      resources:
        limits: {cpu: "4", memory: 4Gi, ephemeral-storage: 12Gi}
        requests: {cpu: 10m, memory: 32Mi}
EOF
    ) || return 1
    printf '%s -> %s\n' "$1" "$result"
    if [ "$2" = yes ]; then
        [ "$result" = '1 1 1 1 [NET_ADMIN] 4Gi 2' ]
    else
        case "$result" in
            *NET_ADMIN*|*"1 "*) return 1 ;;
            *" 4Gi 2") return 0 ;;
            *) return 1 ;;
        esac
    fi
}

devices_ready() {
    counts=$(kubectl get node node1 -o go-template='{{index .status.allocatable "devic.es/kvm"}} {{index .status.allocatable "devic.es/tun"}}') || return 1
    printf '%s\n' "$counts" | awk 'NF != 2 || $1+0 < 1 || $2+0 < 1 {exit 1}'
}

check() {
    kubectl get node node1 -o custom-columns='NODE:.metadata.name,KVM:.status.allocatable.devic\.es/kvm,TUN:.status.allocatable.devic\.es/tun'
    devices_ready || { echo "节点尚未注册两种设备，或可分配数量为 0。" >&2; return 1; }
    verify sibei/nemesiis:latest-kvm yes &&
    verify registry.example.org:5000/other/test:v2-kvm yes &&
    verify other/test-kvm:latest no &&
    verify other/test:latest-kvm-debug no
}

case "${1:-}" in
    install)
        test -c /dev/kvm && test -c /dev/net/tun || { echo "在 node1 上检查 /dev/kvm 和 /dev/net/tun" >&2; exit 1; }
        kubectl get ns "$namespace" -o name
        kubectl get node node1 -o name
        kubectl apply --dry-run=server -f 02-policy.yaml
        if [ -z "$(kubectl get ds -n kube-system "$name" --ignore-not-found -o name)" ]; then
            existing=$(kubectl get node node1 -o go-template='{{range $k, $v := .status.allocatable}}{{if and (ne $v "0") (or (eq $k "devic.es/kvm") (eq $k "devic.es/tun"))}}{{$k}} {{end}}{{end}}')
            if [ -n "$existing" ]; then
                echo "检测到已有设备资源 $existing，请先确认现有插件，避免重复注册。" >&2
                exit 1
            fi
        fi
        kubectl apply -f 01-devices.yaml
        kubectl -n kube-system rollout status ds/"$name" --timeout=180s
        retries=45
        until devices_ready; do
            retries=$((retries-1))
            [ "$retries" -gt 0 ] || { echo "设备注册超时，请检查插件日志。" >&2; exit 1; }
            sleep 2
        done
        kubectl apply -f 02-policy.yaml
        sleep 2
        check || { echo "检查未通过，请核对 GZCTF 和 kubectl 的 API 用户身份及策略状态。" >&2; exit 1; }
        ;;
    check) check ;;
    remove)
        active=$(kubectl get pods -A -o go-template='{{range .items}}{{$p := .}}{{range .spec.containers}}{{if .resources.limits}}{{if or (index .resources.limits "devic.es/kvm") (index .resources.limits "devic.es/tun")}}{{$p.metadata.namespace}}/{{$p.metadata.name}} {{end}}{{end}}{{end}}{{end}}')
        if [ -n "$active" ]; then
            echo "请先关闭使用这些设备的实例 $active" >&2
            exit 1
        fi
        kubectl delete mutatingadmissionpolicybinding "$policy" --ignore-not-found
        kubectl delete mutatingadmissionpolicy "$policy" --ignore-not-found
        kubectl delete -f 01-devices.yaml --ignore-not-found
        ;;
    *) echo "sh manage.sh install | check | remove" >&2; exit 2 ;;
esac
