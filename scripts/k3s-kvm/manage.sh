#!/bin/sh
set -eu
cd "$(dirname "$0")"
name=gzctf-kvm-devices
namespace=gzctf-challenges
policy=gzctf-kvm-by-tag
node=node1

fail() { echo "$*" >&2; exit 1; }

usage() {
    echo '用法: sh manage.sh install [--max 台数] | check | remove'
    echo '安装仅设置 KVM 并发上限。CPU 和内存由 GZCTF 按题目配置。'
}

validate_max() {
    case "$1" in ''|0*|*[!0-9]*) fail "并发数必须是正整数，不能有前导零。" ;; esac
    [ "${#1}" -le 5 ] && [ "$1" -le 65535 ] || fail "并发数最大为 65535。"
}

current_max() {
    limits=$(kubectl -n kube-system get ds "$name" --ignore-not-found \
        -o go-template='{{range (index .spec.template.spec.containers 0).args}}{{.}}{{"\n"}}{{end}}')
    old_max=$(printf '%s\n' "$limits" | awk '/- count:/ {print $3; exit}')
    validate_max "${old_max:-1}"
}

configure() {
    if [ "$#" -eq 0 ]; then
        printf '管理员和选手共享配额，节点最多同时运行多少台虚拟化靶机 [%s]：' "${old_max:-1}" >&2
        IFS= read -r answer || fail "输入中断。无人值守安装请提供 --max。"
        max=${answer:-${old_max:-1}}
    elif [ "$#" -eq 2 ] && [ "$1" = --max ]; then
        max=$2
    else
        usage >&2
        exit 2
    fi
    validate_max "$max"
}

active_pods() {
    kubectl get pods -A -o go-template='{{range .items}}{{$p := .}}{{if and (ne .status.phase "Succeeded") (ne .status.phase "Failed")}}{{range .spec.containers}}{{if .resources.limits}}{{if or (index .resources.limits "devic.es/kvm") (index .resources.limits "devic.es/tun")}}{{$p.metadata.namespace}}/{{$p.metadata.name}} {{end}}{{end}}{{end}}{{end}}{{end}}'
}

devices_ready() {
    counts=$(kubectl get node "$node" -o go-template='{{index .status.allocatable "devic.es/kvm"}} {{index .status.allocatable "devic.es/tun"}}') || return 1
    [ "$counts" = "$max $max" ]
}

verify() {
    # 用两种题目规格检查准入策略是否原样保留容器配置。
    image=$1
    expected_devices=$2
    cpu_limit=$3
    memory_limit=$4
    result=$(kubectl create --dry-run=server -o go-template='{{with index .spec.containers 0}}{{index .resources.limits "devic.es/kvm"}} {{index .resources.requests "devic.es/kvm"}} {{index .resources.limits "devic.es/tun"}} {{index .resources.requests "devic.es/tun"}} {{.securityContext.capabilities.add}} {{.resources.requests.cpu}} {{.resources.limits.cpu}} {{.resources.requests.memory}} {{.resources.limits.memory}} {{index .resources.limits "ephemeral-storage"}} {{len .ports}}{{range .env}} {{.name}}={{.value}}{{end}}{{end}}' -f - <<EOF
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
      image: "$image"
      env: [{name: GZCTF_CHALLENGE_ID, value: "46"}]
      ports: [{containerPort: 80}, {containerPort: 3389}]
      resources:
        limits: {cpu: "$cpu_limit", memory: "$memory_limit", ephemeral-storage: 12Gi}
        requests: {cpu: 10m, memory: 32Mi}
EOF
    ) || return 1
    expected="$expected_devices 10m $cpu_limit 32Mi $memory_limit 12Gi 2 GZCTF_CHALLENGE_ID=46"
    if [ "$result" != "$expected" ]; then
        printf '检查失败 %s\n预期 %s\n实际 %s\n' "$image" "$expected" "$result" >&2
        return 1
    fi
    printf '通过 %s  CPU %s  内存 %s\n' "$image" "$cpu_limit" "$memory_limit"
}

check() {
    kubectl get node "$node" -o custom-columns='NODE:.metadata.name,KVM:.status.allocatable.devic\.es/kvm,TUN:.status.allocatable.devic\.es/tun' || return 1
    devices_ready || { echo "预期 KVM、TUN 各 $max 个配额。" >&2; return 1; }
    enabled='1 1 1 1 [NET_ADMIN]'
    disabled='<no value> <no value> <no value> <no value> <no value>'
    verify sibei/nemesiis:latest-kvm "$enabled" 4 4Gi || return 1
    verify registry.example.org:5000/other/test:v2-kvm "$enabled" 1500m 2560Mi || return 1
    verify other/test-kvm:latest "$disabled" 4 4Gi || return 1
    verify other/test:latest-kvm-debug "$disabled" 1500m 2560Mi || return 1
    echo "虚拟化实例并发上限 $max 台，CPU 和内存沿用 GZCTF 题目设置。"
}

install() {
    test -c /dev/kvm && test -c /dev/net/tun || fail "在 $node 上检查 /dev/kvm 和 /dev/net/tun。"
    kubectl get ns "$namespace" -o name
    kubectl get node "$node" -o name
    current_max
    configure "$@"
    if [ -z "$old_max" ]; then
        existing=$(kubectl get node "$node" -o go-template='{{range $k, $v := .status.allocatable}}{{if and (ne $v "0") (or (eq $k "devic.es/kvm") (eq $k "devic.es/tun"))}}{{$k}} {{end}}{{end}}')
        [ -z "$existing" ] || fail "已有设备资源 $existing，请先核对现有插件。"
    elif [ "$max" -lt "$old_max" ]; then
        active=$(active_pods)
        [ -z "$active" ] || fail "缩容前请先关闭使用设备的实例 $active"
    fi

    work=$(mktemp -d)
    trap 'rm -rf -- "$work"' EXIT
    sed -E "s/^([[:space:]]*- count: )[0-9]+$/\1$max/" 01-devices.yaml > "$work/devices.yaml"
    [ "$(grep -c -- "- count: $max$" "$work/devices.yaml")" -eq 2 ] ||
        fail "设备清单应包含 KVM 和 TUN 两处 count。"
    if grep -Eq 'vmCpu|vmMemoryMi|CPU_CORES|RAM_SIZE' 02-policy.yaml; then
        fail "检测到旧版资源策略，请一起更新 02-policy.yaml。"
    fi
    kubectl apply --dry-run=server -f "$work/devices.yaml" -f 02-policy.yaml
    kubectl apply -f "$work/devices.yaml"
    kubectl -n kube-system rollout status ds/"$name" --timeout=180s
    retries=45
    until devices_ready; do
        retries=$((retries-1))
        [ "$retries" -gt 0 ] || fail "配额未更新到 $max，请检查插件日志。"
        sleep 2
    done
    kubectl apply -f 02-policy.yaml
    sleep 2
    check || fail "检查未通过，请核对 GZCTF 和 kubectl 的 API 用户身份及策略状态。"
}

action=${1:-}
if [ "$#" -gt 0 ]; then shift; fi
case "$action" in
    install) install "$@" ;;
    check)
        current_max
        max=$old_max
        [ -n "$max" ] || fail "未找到设备插件配置。"
        check
        ;;
    remove)
        active=$(active_pods)
        [ -z "$active" ] || fail "请先关闭使用这些设备的实例 $active"
        kubectl delete mutatingadmissionpolicybinding "$policy" --ignore-not-found
        kubectl delete mutatingadmissionpolicy "$policy" --ignore-not-found
        kubectl delete -f 01-devices.yaml --ignore-not-found
        ;;
    -h|--help) usage ;;
    *) usage >&2; exit 2 ;;
esac
