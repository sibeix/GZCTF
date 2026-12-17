# GZCTF 题目容器按镜像标签启用 KVM

这是一个可选的 K3s 扩展，独立于 GZCTF 应用镜像和数据库。新建题目实例时，镜像标签以小写 `-kvm` 结尾，准入策略就为容器申请 `/dev/kvm`、`/dev/net/tun` 各一个配额，并添加 `NET_ADMIN`。管理员测试实例和选手实例使用同一规则。

| 镜像示例 | 自动分配 |
| --- | --- |
| `sibei/nemesiis:latest-kvm` | 是 |
| `registry.example.org:5000/other/test:v2-kvm` | 是 |
| `other/test-kvm:latest` | 否 |
| `other/test:latest-kvm-debug` | 否 |
| `other/test:kvm` | 否 |

## 安装前核对

在目标 K3s 节点上运行以下命令。脚本使用当前 `kubectl` 上下文，集群需提供 `admissionregistration.k8s.io/v1` 下的两种原生变更准入策略资源。

```sh
kubectl get nodes
kubectl api-resources | grep -i mutatingadmissionpolic
ls -l /dev/kvm /dev/net/tun /var/lib/kubelet/device-plugins
```

- [01-devices.yaml](01-devices.yaml) 使用固定摘要的 Generic Device Plugin，默认部署到主机名标签为 `node1` 的节点。节点名或主机名标签不同时，核对清单和 [manage.sh](manage.sh) 中的 `node1`。若其他插件已提供同名设备，脚本会停止以避免冲突。仅应用 `02-policy.yaml` 可复用已有插件，此时由现有插件设置并发配额。
- [02-policy.yaml](02-policy.yaml) 仅匹配 `gzctf-challenges` 中新建的单容器题目 Pod，要求使用独立网络、带有 GZCTF 的 `ChallengeId` 和 `ResourceId` 标签，且资源 ID、Pod 名和容器名相同。自定义命名空间时同步修改脚本和策略。
- 用 GZCTF 实际的 kubeconfig 执行 `kubectl --kubeconfig=/path/to/kube-config.yaml auth whoami`。将策略中 `gzctf-client` 的用户名与输出的 `Username` 对齐。默认值 `system:admin` 是共享管理身份。建议使用 GZCTF 专用的 API 身份。题目 Pod 的 ServiceAccount 与创建它的 API 身份不同。

### 权限范围

规则允许任意镜像仓库。能设置题目镜像的人可以通过标签为镜像申请虚拟化设备和网络管理权限，应将此权限限于可信人员。设备插件向节点注册资源，准入策略仅控制自动注入，其他有权创建 Pod 的主体仍可显式请求设备。

## 安装、升级和调整并发

将整个 `scripts/k3s-kvm` 目录复制到目标节点，进入该目录后运行以下命令。

```sh
sh manage.sh install
```

安装只询问节点上最多同时运行多少台虚拟化靶机。回车沿用已部署的设备配额，首次安装默认 1 台。管理员测试和选手实例共享配额。也可以直接指定并发上限，例如 4 台。

```sh
sh manage.sh install --max 4
```

**从统一规格版升级**时，一起更新 `manage.sh`、`01-devices.yaml` 和 `02-policy.yaml`，保留自定义节点、命名空间与 API 用户。执行 `install` 原地替换旧策略，去掉以前命令中的 `--cpu` 和 `--memory`。升级后的策略只对新建 Pod 生效，已有实例重建后采用新配置。

## 按题目设置资源

- GZCTF 后台控制每道题的容器 CPU 和内存上限。CPU 输入框以 0.1 核为单位，填 `20` 表示 2 核，填 `40` 表示 4 核。内存填 `4096` 表示 4 GiB。策略保留 GZCTF 提交的资源请求、上限、端口和环境变量。
- 虚拟机看到的 vCPU 和内存由镜像启动参数决定。基于 dockur/windows 的题目可以使用[可选的镜像启动脚本](guest/)读取容器的 cgroup v2 上限，自动换算 `CPU_CORES` 和 `RAM_SIZE`。例如 CPU 填 `50`、内存填 `4096`，容器上限为 5 核、4 GiB，传给 QEMU 的参数为 5 vCPU、3072 MiB。使用该功能需要重新打包对应的题目镜像。
- 并发数只控制设备配额。配额用尽时新实例排队，资源请求、临时存储和节点实际负载也会影响可运行数量。缩减并发前先关闭使用设备的实例，包括排队的实例。

## 检查

安装脚本等待两种设备的可分配数都达到设定值并运行自检。已安装时可单独执行以下命令。

```sh
sh manage.sh check
```

自检分区展示节点配额、实际题目实例、模拟准入检查和结果汇总。终端下使用颜色标记结果，设置 `NO_COLOR=1` 或重定向输出可关闭颜色。

- **实际题目实例**从题目命名空间读取虚拟化 Pod，显示题目、队伍、运行阶段、镜像、调度请求、容器上限、设备和端口。需要列出 Pod 的权限。Windows 内部规格可通过镜像启动日志核对。
- **模拟准入检查**用当前 `kubectl` 身份提交四个服务端 dry-run 样例，核对标签、设备、权限、CPU、内存、原有环境变量、临时存储和双端口。此区域的 CPU 和内存仅用于测试。若安装者和 GZCTF 的 API 身份不同，请用策略匹配的身份核对注入结果。

## 使用与维护

在后台填写已发布的镜像标签和题目服务端口，保存后重新创建实例。Windows 虚拟机启动后，等待内部服务就绪再访问入口。

```sh
kubectl -n kube-system logs ds/gzctf-kvm-devices --tail=30
kubectl -n gzctf-challenges get pods,svc
kubectl describe node node1
```

## 卸载

先关闭使用这些设备的实例。完整安装时执行 `sh manage.sh remove`，脚本将依次删除策略绑定、策略和本目录的设备插件。若只安装了准入策略，执行 `kubectl delete -f 02-policy.yaml`。
