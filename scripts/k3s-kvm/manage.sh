#!/bin/sh
set -eu
cd "$(dirname "$0")"
name=gzctf-kvm-devices
namespace=gzctf-challenges
policy=gzctf-kvm-by-tag
node=node1

fail() { echo "$*" >&2; exit 1; }

usage() {
    echo '用法: sh manage.sh install [--cpu 核数 --memory 2Gi --max 台数] | check | remove'
    echo '内存可写 2、2G、2Gi 或 1536Mi。每台 Pod 另加 1 GiB 运行开销。'
}

number() {
    case "$1" in ''|0*|*[!0-9]*) fail "$2 必须是正整数，不能有前导零。" ;; esac
    [ "${#1}" -le 8 ] && [ "$1" -le "$3" ] || fail "$2 超出范围（最大 $3）。"
}

memory_mi() {
    input=$(printf '%s' "$1" | tr '[:lower:]' '[:upper:]')
    value=${input%%[!0-9]*}
    case "${input#"$value"}" in
        MI|MIB|M|MB) scale=1 ;;
        ''|GI|GIB|G|GB) scale=1024 ;;
        *) fail "内存请填整数 GiB 或 MiB，例如 2、2Gi 或 1536Mi。" ;;
    esac
    number "$value" 内存 "$((16777216 / scale))"
    [ "$((value * scale))" -ge 130 ] || fail "客户机内存至少为 130Mi。"
    echo "$((value * scale))"
}

# 从已部署的策略和设备插件读取上次设置，兼容旧版清单。
current() {
    sizes=$(kubectl get mutatingadmissionpolicy "$policy" --ignore-not-found \
        -o go-template='{{range .spec.variables}}{{if or (eq .name "vmCpu") (eq .name "vmMemoryMi")}}{{.name}}={{.expression}}{{"\n"}}{{end}}{{end}}')
    old_cpu=$(printf '%s\n' "$sizes" | sed -n 's/^vmCpu=//p')
    old_memory=$(printf '%s\n' "$sizes" | sed -n 's/^vmMemoryMi=//p')
    limits=$(kubectl -n kube-system get ds "$name" --ignore-not-found \
        -o go-template='{{range (index .spec.template.spec.containers 0).args}}{{.}}{{"\n"}}{{end}}')
    old_max=$(printf '%s\n' "$limits" | awk '/- count:/ {print $3; exit}')
    old_cpu=${old_cpu:-0}
    old_memory=${old_memory:-0}
    number "${old_max:-1}" 并发数 65535
    if [ "$old_cpu" != 0 ] || [ "$old_memory" != 0 ]; then
        number "$old_cpu" CPU 65535
        number "$old_memory" 内存 16777216
    fi
}

ask() {
    printf '%s [%s]：' "$1" "$2" >&2
    IFS= read -r answer || fail "输入中断。无人值守安装请提供 --cpu、--memory 和 --max。"
    printf '%s\n' "${answer:-$2}"
}

configure() {
    if [ "$#" -eq 0 ]; then
        default_cpu=$old_cpu
        default_ram=$old_memory
        if [ "$old_cpu" = 0 ]; then default_cpu=2; default_ram=2048; fi
        echo "新建的 -kvm 实例统一使用以下规格，覆盖题目原有的 CPU 和内存设置。"
        echo "容器在客户机内存基础上另加 1 GiB，管理员测试与选手共享并发上限。"
        cpu=$(ask "每台 vCPU 核数" "$default_cpu")
        memory=$(ask "每台虚拟机内存（默认单位 GiB，也可填 1536Mi）" "${default_ram}Mi")
        max=$(ask "节点最多同时运行多少台" "${old_max:-1}")
    else
        cpu= memory= max=
        while [ "$#" -gt 0 ]; do
            [ "$#" -ge 2 ] || fail "参数 $1 缺少值。"
            case "$1" in
                --cpu) cpu=$2 ;;
                --memory) memory=$2 ;;
                --max) max=$2 ;;
                *) fail "未知选项 $1" ;;
            esac
            shift 2
        done
    fi
    number "$cpu" CPU 65535
    ram=$(memory_mi "$memory")
    number "$max" 并发数 65535
    echo "每台 $cpu vCPU、$ram MiB，Pod 申请及上限 $cpu 核、$((ram + 1024)) MiB。"
    echo "并发上限 $max 台，满载合计 $((cpu * max)) 核、$(((ram + 1024) * max)) MiB。"
    capacity=$(kubectl get node "$node" -o go-template='{{.status.allocatable.cpu}} {{.status.allocatable.memory}}')
    printf '%s\n' "$capacity" | awk -v cores="$cpu" -v memory="$((ram + 1024))" -v count="$max" '
        {
            cpu = $1 ~ /m$/ ? $1 / 1000 : $1 + 0
            if ($2 ~ /Ki$/) mib = $2 / 1024
            else if ($2 ~ /Mi$/) mib = $2 + 0
            else if ($2 ~ /Gi$/) mib = $2 * 1024
            else if ($2 ~ /^[0-9]+$/) mib = $2 / 1048576
            else next
            if (cores > cpu || memory > mib) {
                print "单台规格超过节点可分配的 CPU 或内存，请调小后重试。"
                exit 1
            }
            if (cores * count > cpu || memory * count > mib)
                print "提示：满载需求超过节点可分配资源，部分实例将等待调度。"
        }' >&2
}

active_pods() {
    kubectl get pods -A -o go-template='{{range .items}}{{$p := .}}{{if and (ne .status.phase "Succeeded") (ne .status.phase "Failed")}}{{range .spec.containers}}{{if .resources.limits}}{{if or (index .resources.limits "devic.es/kvm") (index .resources.limits "devic.es/tun")}}{{$p.metadata.namespace}}/{{$p.metadata.name}} {{end}}{{end}}{{end}}{{end}}{{end}}'
}

devices_ready() {
    counts=$(kubectl get node "$node" -o go-template='{{index .status.allocatable "devic.es/kvm"}} {{index .status.allocatable "devic.es/tun"}}') || return 1
    [ "$counts" = "$max $max" ]
}

verify() {
    # 只读取测试对象，检查原有变量、端口、存储和资源设置。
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
      image: "$1"
      env: [{name: GZCTF_CHALLENGE_ID, value: "46"}]
      ports: [{containerPort: 80}, {containerPort: 3389}]
      resources:
        limits: {cpu: "4", memory: 4Gi, ephemeral-storage: 12Gi}
        requests: {cpu: 10m, memory: 32Mi}
EOF
    ) || return 1
    printf '%s -> %s\n' "$1" "$result"
    resources='10m 4 32Mi 4Gi'
    envs='GZCTF_CHALLENGE_ID=46'
    if [ "$2" = yes ]; then
        devices='1 1 1 1 [NET_ADMIN]'
        if [ "$cpu" != 0 ]; then
            pod_mi=$((ram + 1024))
            memory="${pod_mi}Mi"
            if [ "$((pod_mi % 1024))" -eq 0 ]; then memory="$((pod_mi / 1024))Gi"; fi
            if [ "$((pod_mi % 1048576))" -eq 0 ]; then memory="$((pod_mi / 1048576))Ti"; fi
            resources="$cpu $cpu $memory $memory"
            envs="$envs CPU_CORES=$cpu RAM_SIZE=${ram}M"
        fi
    else
        devices='<no value> <no value> <no value> <no value> <no value>'
    fi
    [ "$result" = "$devices $resources 12Gi 2 $envs" ]
}

check() {
    kubectl get node "$node" -o custom-columns='NODE:.metadata.name,KVM:.status.allocatable.devic\.es/kvm,TUN:.status.allocatable.devic\.es/tun' || return 1
    devices_ready || { echo "预期 KVM、TUN 各 $max 个配额。" >&2; return 1; }
    if [ "$cpu" = 0 ]; then
        echo "当前沿用题目和镜像的 CPU、内存设置，最多 $max 台。"
    else
        echo "每台 $cpu vCPU、$ram MiB，Pod 内存 $((ram + 1024)) MiB，最多 $max 台。"
    fi
    verify sibei/nemesiis:latest-kvm yes &&
    verify registry.example.org:5000/other/test:v2-kvm yes &&
    verify other/test-kvm:latest no &&
    verify other/test:latest-kvm-debug no
}

install() {
    test -c /dev/kvm && test -c /dev/net/tun || fail "在 $node 上检查 /dev/kvm 和 /dev/net/tun。"
    kubectl get ns "$namespace" -o name
    kubectl get node "$node" -o custom-columns='节点:.metadata.name,CPU:.status.allocatable.cpu,内存:.status.allocatable.memory'
    current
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
    sed -e "/name: vmCpu$/ { n; s/\"0\"/\"$cpu\"/; }" \
        -e "/name: vmMemoryMi$/ { n; s/\"0\"/\"$ram\"/; }" 02-policy.yaml > "$work/policy.yaml"
    [ "$(grep -c -- "- count: $max$" "$work/devices.yaml")" -eq 2 ] &&
        grep -A1 'name: vmCpu$' "$work/policy.yaml" | grep -q "expression: \"$cpu\"" &&
        grep -A1 'name: vmMemoryMi$' "$work/policy.yaml" | grep -q "expression: \"$ram\"" ||
        fail "脚本与清单版本不一致，请同时更新两个 YAML 和 manage.sh。"
    kubectl apply --dry-run=server -f "$work"
    kubectl apply -f "$work/devices.yaml"
    kubectl -n kube-system rollout status ds/"$name" --timeout=180s
    retries=45
    until devices_ready; do
        retries=$((retries-1))
        [ "$retries" -gt 0 ] || fail "配额未更新到 $max，请检查插件日志。"
        sleep 2
    done
    kubectl apply -f "$work/policy.yaml"
    sleep 2
    check || fail "检查未通过，请核对 GZCTF 和 kubectl 的 API 用户身份及策略状态。"
}

action=${1:-}
if [ "$#" -gt 0 ]; then shift; fi
case "$action" in
    install) install "$@" ;;
    check)
        current
        cpu=$old_cpu
        ram=$old_memory
        max=${old_max:-}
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
