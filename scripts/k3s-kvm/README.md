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

- [01-devices.yaml](01-devices.yaml) 使用固定摘要的 Generic Device Plugin，默认部署到主机名标签为 `node1` 的节点。节点名或主机名标签不同时，核对清单和 [manage.sh](manage.sh) 中的 `node1`。已有插件提供 `devic.es/kvm` 和 `devic.es/tun` 的集群可直接复用，单独执行 `kubectl apply -f 02-policy.yaml`。
- [02-policy.yaml](02-policy.yaml) 仅匹配 `gzctf-challenges` 中新建的单容器题目 Pod，要求使用独立网络、带有 GZCTF 的 `ChallengeId` 和 `ResourceId` 标签，且资源 ID、Pod 名和容器名相同。自定义命名空间时同步修改脚本和策略。
- 用 GZCTF 实际的 kubeconfig 执行 `kubectl --kubeconfig=/path/to/kube-config.yaml auth whoami`。将策略中 `gzctf-client` 的用户名与输出的 `Username` 对齐。默认值 `system:admin` 是共享管理身份。建议使用 GZCTF 专用的 API 身份。题目 Pod 的 ServiceAccount 与创建它的 API 身份不同。

### 权限范围

规则允许任意镜像仓库。能设置题目镜像的人可以通过标签为镜像申请虚拟化设备和网络管理权限，应将此权限限于可信人员。设备插件向节点注册资源，准入策略仅控制自动注入，其他有权创建 Pod 的主体仍可显式请求设备。

## 安装和检查

从 `feature/multi-port` 分支的仓库根目录执行，也可以将整个 `scripts/k3s-kvm` 目录复制到节点后在目录内运行脚本。

```sh
cd scripts/k3s-kvm
sh manage.sh install
```

安装脚本会等待设备注册并运行自检。已安装时可单独运行以下命令。

```sh
sh manage.sh check
```

自检使用当前 `kubectl` 身份提交服务端 dry-run。如果安装者和 GZCTF 的 API 身份不同，请用策略匹配的身份核对注入结果。匹配项应显示 `1 1 1 1 [NET_ADMIN] 4Gi 2`，其余样例的设备与权限字段应为空。自检检查节点资源及准入结果，实际启动还需通过 GZCTF 创建实例。

## 使用与维护

在后台填写已发布的镜像标签和题目服务端口，保存后重新创建实例。Windows 虚拟机启动后，等待内部服务就绪再访问入口。

默认两处 `count` 均为 `1`，同一节点上的管理员和选手共享一个虚拟化实例配额。配额用尽时新 Pod 会等待调度。按节点的可用内存、CPU 和临时存储同步调整两处 `count`，然后重新执行 `sh manage.sh install`。设备配额不为虚拟机预留内存。

```sh
kubectl -n kube-system logs ds/gzctf-kvm-devices --tail=30
kubectl -n gzctf-challenges get pods,svc
kubectl describe node node1
```

## 卸载

先关闭使用这些设备的实例。完整安装时执行 `sh manage.sh remove`，脚本将依次删除策略绑定、策略和本目录的设备插件。若只安装了准入策略，执行 `kubectl delete -f 02-policy.yaml`。
