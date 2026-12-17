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

- [01-devices.yaml](01-devices.yaml) 使用固定摘要的 Generic Device Plugin，默认部署到主机名标签为 `node1` 的节点。节点名或主机名标签不同时，核对清单和 [manage.sh](manage.sh) 中的 `node1`。若其他插件已提供同名设备，脚本会停止以避免冲突。仅应用原始 `02-policy.yaml` 可复用已有插件，此时 CPU 和内存沿用题目与镜像配置。
- [02-policy.yaml](02-policy.yaml) 仅匹配 `gzctf-challenges` 中新建的单容器题目 Pod，要求使用独立网络、带有 GZCTF 的 `ChallengeId` 和 `ResourceId` 标签，且资源 ID、Pod 名和容器名相同。自定义命名空间时同步修改脚本和策略。
- 用 GZCTF 实际的 kubeconfig 执行 `kubectl --kubeconfig=/path/to/kube-config.yaml auth whoami`。将策略中 `gzctf-client` 的用户名与输出的 `Username` 对齐。默认值 `system:admin` 是共享管理身份。建议使用 GZCTF 专用的 API 身份。题目 Pod 的 ServiceAccount 与创建它的 API 身份不同。

### 权限范围

规则允许任意镜像仓库。能设置题目镜像的人可以通过标签为镜像申请虚拟化设备和网络管理权限，应将此权限限于可信人员。设备插件向节点注册资源，准入策略仅控制自动注入，其他有权创建 Pod 的主体仍可显式请求设备。

## 安装、升级和调整规格

从 `feature/multi-port` 分支的仓库根目录执行，也可以将整个 `scripts/k3s-kvm` 目录复制到节点后在目录内运行脚本。

```sh
cd scripts/k3s-kvm
sh manage.sh install
```

旧版升级时同步更新 `manage.sh`、`01-devices.yaml` 和 `02-policy.yaml`，保留自定义的节点、命名空间与 API 用户。直接运行 `install` 即可原地更新。脚本按顺序询问三项配置，回车沿用集群中上次安装的值。首次升级旧版时会读取已部署的设备数量。

| 输入 | 首次安装默认值 | 生效范围 |
| --- | --- | --- |
| 每台 vCPU | 2 | 整数核数，同时设置 `CPU_CORES` 及 Pod CPU 申请量和上限 |
| 每台虚拟机内存 | 2048Mi | `2`、`2Gi` 均代表 2 GiB，也可填 `1536Mi`。脚本以 MiB 设置 `RAM_SIZE`，并在此基础上给 Pod 额外预留 1 GiB |
| 最大并发数 | 1 | 同步设置 KVM 和 TUN 的分配数量，管理员和选手共享 |

也可以一次传入三个参数。例如每台 2 核、2 GiB 客户机内存、最多 4 台。

```sh
sh manage.sh install --cpu 2 --memory 2Gi --max 4
```

示例中每个 Pod 申请并限制为 2 核、3 GiB，四台共需 8 核、12 GiB，此外还要满足各题的临时存储请求。实际可运行数量还取决于节点可调度资源及其他负载。超出配额的实例会排队。缩减并发前先关闭使用设备的实例，包括排队的实例。

**新建的所有 `-kvm` 实例统一使用上述配置**，覆盖后台 CPU、内存及镜像中的同名环境变量，保留题目端口、存储、队伍信息和 Flag。已有实例重建后生效。镜像需支持 `CPU_CORES` 和 `RAM_SIZE` 才能同步设置客户机规格。普通题目继续使用后台配置。

## 检查

安装脚本等待两种设备的可分配数都达到设定值并运行自检。已安装时可单独执行以下命令。

```sh
sh manage.sh check
```

自检会显示当前规格和最大并发数，并使用当前 `kubectl` 身份提交服务端 dry-run。匹配项中的 `1 1 1 1` 表示每个 Pod 各请求和限制一个 KVM、TUN 配额。节点总配额见首行表格。检查同时验证 CPU、内存、环境变量、临时存储和双端口。若安装者和 GZCTF 的 API 身份不同，请用策略匹配的身份核对注入结果。

## 使用与维护

在后台填写已发布的镜像标签和题目服务端口，保存后重新创建实例。Windows 虚拟机启动后，等待内部服务就绪再访问入口。

```sh
kubectl -n kube-system logs ds/gzctf-kvm-devices --tail=30
kubectl -n gzctf-challenges get pods,svc
kubectl describe node node1
```

## 卸载

先关闭使用这些设备的实例。完整安装时执行 `sh manage.sh remove`，脚本将依次删除策略绑定、策略和本目录的设备插件。若只安装了准入策略，执行 `kubectl delete -f 02-policy.yaml`。
