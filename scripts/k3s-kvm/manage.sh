#!/bin/sh
set -eu
cd "$(dirname "$0")"
name=gzctf-kvm-devices
namespace=gzctf-challenges
policy=gzctf-kvm-by-tag
node=node1

green= red= cyan= reset=
if [ -t 1 ] && [ -z "${NO_COLOR:-}" ] && [ "${TERM:-}" != dumb ]; then
    green=$(printf '\033[32m')
    red=$(printf '\033[31m')
    cyan=$(printf '\033[1;36m')
    reset=$(printf '\033[0m')
fi

heading() { printf '\n%s── %s ──%s\n' "$cyan" "$1" "$reset"; }
ok() { printf '  %s[通过]%s %s\n' "$green" "$reset" "$1"; }
error() { printf '  %s[失败]%s %s\n' "$red" "$reset" "$1" >&2; }
fail() { error "$1"; exit 1; }

usage() {
    heading 'GZCTF · K3s 虚拟化管理'
    echo '  sh manage.sh install             安装或更新，交互设置并发数'
    echo '  sh manage.sh install --max 30    设置并发上限为 30 台'
    echo '  sh manage.sh check               查看集群、题目实例与模拟检查'
    echo '  sh manage.sh remove              卸载准入策略和设备插件'
    echo '  CPU 和内存上限由 GZCTF 后台按题目配置。'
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
        error "$image 的准入结果与预期不符"
        printf '    预期  %s\n    实际  %s\n' "$expected" "$result" >&2
        return 1
    fi
    ok "$image"
    printf '         CPU %-6s  内存 %-8s  %s\n' "$cpu_limit" "$memory_limit" "$5"
}

instances() {
    heading "实际题目实例 · $namespace"
    # 只选择供展示的字段，避免把 Flag、密钥或环境变量写入终端。
    rows=$(kubectl get pods -n "$namespace" -l gzctf.gzti.me/ChallengeId -o go-template='
{{- range .items -}}
  {{- $pod := . -}}
  {{- range .spec.containers -}}
    {{- $limits := .resources.limits -}}
    {{- printf "%s|%s|%s|%v|%s|" $pod.metadata.name $pod.status.phase (index $pod.metadata.labels "gzctf.gzti.me/ChallengeId") (index $pod.metadata.labels "gzctf.gzti.me/TeamId") .image -}}
    {{- if $limits -}}
      {{- printf "%v|%v|%v|%v|%v|" $limits.cpu $limits.memory (index $limits "ephemeral-storage") (index $limits "devic.es/kvm") (index $limits "devic.es/tun") -}}
    {{- else -}}-|-|-|-|-|{{- end -}}
    {{- range .securityContext.capabilities.add -}}{{.}} {{end -}}|
    {{- range $i, $port := .ports -}}{{if $i}}, {{end}}{{$port.containerPort}}{{end -}}|
    {{- if .resources.requests -}}{{printf "%v|%v" .resources.requests.cpu .resources.requests.memory}}{{else}}-|-{{end -}}
    {{- "\n" -}}
  {{- end -}}
{{- end -}}') || return 1
    printf '%s\n' "$rows" | awk -F '|' '
        function display(v) { return v == "" || v == "<nil>" ? "-" : v }
        NF >= 12 && ($5 ~ /:[^\/@:]+-kvm(@sha256:[0-9a-fA-F]+)?$/ || $9+0 > 0 || $10+0 > 0) {
            n++
            if ($2 == "Running") running++
            if ($2 == "Pending") pending++
            printf "  [%s] %s   题目 %s   队伍 %s\n", $2, $1, $3, display($4)
            printf "    镜像      %s\n", $5
            printf "    调度请求  CPU %s   内存 %s\n", display($13), display($14)
            printf "    容器上限  CPU %s   内存 %s   临时存储 %s\n", display($6), display($7), display($8)
            printf "    设备申请  KVM %d   TUN %d   NET_ADMIN %s   容器端口 %s\n", $9+0, $10+0, ($11 ~ /(^| )NET_ADMIN( |$)/ ? "有" : "无"), display($12)
        }
        END {
            if (n) printf "  共 %d 个虚拟化实例，运行中 %d，等待中 %d。\n", n, running, pending
            else print "  当前没有虚拟化题目实例。"
        }' || return 1
    echo '  这里显示 Pod 配置。Windows 实际规格取决于镜像启动参数。'
}

check() {
    heading 'GZCTF · K3s 虚拟化自检'
    printf '  节点      %s     并发上限  %s 台（管理员和选手共享）\n' "$node" "$max"
    failed=0
    if devices_ready; then
        ok "节点设备配额    KVM $max    TUN $max"
    else
        error "节点报告的 KVM、TUN 配额为 ${counts:-未知}，预期各 $max。"
        failed=1
    fi
    instances || { error "读取题目实例失败，请检查 Pod 列表权限。"; failed=1; }

    heading '模拟准入检查 · 测试样例'
    echo '  仅提交服务端 dry-run，核对设备、权限及原有配置。'
    echo '  样例请求  CPU 10m   内存 32Mi   存储上限 12Gi   TCP 80 / 3389'
    enabled='1 1 1 1 [NET_ADMIN]'
    disabled='<no value> <no value> <no value> <no value> <no value>'
    passed=0
    if verify sibei/nemesiis:latest-kvm "$enabled" 4 4Gi 'KVM + TUN + NET_ADMIN'; then passed=$((passed+1)); fi
    if verify registry.example.org:5000/other/test:v2-kvm "$enabled" 1500m 2560Mi 'KVM + TUN + NET_ADMIN'; then passed=$((passed+1)); fi
    if verify other/test-kvm:latest "$disabled" 4 4Gi '普通容器'; then passed=$((passed+1)); fi
    if verify other/test:latest-kvm-debug "$disabled" 1500m 2560Mi '普通容器'; then passed=$((passed+1)); fi
    heading '检查结果'
    if [ "$failed" -eq 0 ] && [ "$passed" -eq 4 ]; then
        ok "设备配额正常，模拟准入 $passed/4 通过。"
    else
        error "模拟准入 $passed/4 通过，请查看上方失败项。"
        return 1
    fi
}

install() {
    heading '安装或更新 · GZCTF KVM'
    test -c /dev/kvm && test -c /dev/net/tun || fail "在 $node 上检查 /dev/kvm 和 /dev/net/tun。"
    kubectl get ns "$namespace" -o name >/dev/null
    kubectl get node "$node" -o name >/dev/null
    current_max
    printf '  节点  %s   命名空间  %s   当前并发  %s\n' "$node" "$namespace" "${old_max:-未安装}"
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
    heading "更新设备和策略 · 最多 $max 台"
    kubectl apply --dry-run=server -f "$work/devices.yaml" -f 02-policy.yaml >/dev/null
    ok "服务端清单校验"
    kubectl apply -f "$work/devices.yaml" >/dev/null
    kubectl -n kube-system rollout status ds/"$name" --timeout=180s >/dev/null
    retries=45
    until devices_ready; do
        retries=$((retries-1))
        [ "$retries" -gt 0 ] || fail "配额未更新到 $max，请检查插件日志。"
        sleep 2
    done
    ok "KVM 和 TUN 配额已就绪"
    kubectl apply -f 02-policy.yaml >/dev/null
    ok "按 -kvm 标签分配设备的策略已应用"
    sleep 2
    check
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
        heading '卸载 · GZCTF KVM'
        active=$(active_pods)
        [ -z "$active" ] || fail "请先关闭使用这些设备的实例 $active"
        kubectl delete mutatingadmissionpolicybinding "$policy" --ignore-not-found
        kubectl delete mutatingadmissionpolicy "$policy" --ignore-not-found
        kubectl delete -f 01-devices.yaml --ignore-not-found
        ok "卸载完成"
        ;;
    -h|--help) usage ;;
    *) usage >&2; exit 2 ;;
esac
