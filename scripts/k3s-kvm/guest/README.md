# Windows 题目镜像按容器上限设置 QEMU

适用于使用 Bash、`/usr/bin/tini` 和 dockur/windows 的 Linux 题目镜像。脚本先读取容器内的 cgroup v2 文件，再把计算出的环境变量交给原入口。保留原入口中的磁盘初始化、差分盘创建和 `exec /run/entry.sh`。

## 从已有镜像构建

在本目录执行。先用 `docker image inspect` 核对原入口，确保它会使用环境变量并且启动时不依赖额外的 CMD 参数。下面用原镜像和独立的新标签构建。

```sh
docker image inspect sibei/nemesiis:latest-kvm --format '{{json .Config.Entrypoint}} {{json .Config.Cmd}}'
docker buildx build --load \
  --build-arg BASE_IMAGE=sibei/nemesiis:latest-kvm \
  --build-arg ORIGINAL_ENTRYPOINT=/usr/local/bin/nemesiis-entrypoint.sh \
  -t sibei/nemesiis:autosize-kvm .
```

每次基于原始镜像构建。对其他镜像，替换基础镜像、原入口绝对路径和输出标签。部署到 K3s 时将新镜像发布到节点可拉取的仓库，在题目后台填写新标签，保存后重新创建实例。

## 直接集成到已有 Dockerfile

将 `guest-resources.sh` 放进构建上下文，在原 Dockerfile 中复制脚本并按以下顺序设置入口。最后一项换成该题目实际使用的启动脚本。

```dockerfile
COPY --chmod=0755 guest-resources.sh /usr/local/bin/guest-resources.sh
ENTRYPOINT ["/usr/bin/tini", "-s", "/usr/local/bin/guest-resources.sh", "/usr/local/bin/nemesiis-entrypoint.sh"]
```

## 计算与验证

| GZCTF 后台 CPU | 后台内存 | 容器上限 | 传给客户机的参数 |
| --- | --- | --- | --- |
| 40 | 3072 MiB | 4 核、3 GiB | 4 vCPU、2048 MiB |
| 50 | 4096 MiB | 5 核、4 GiB | 5 vCPU、3072 MiB |
| 15 | 2560 MiB | 1.5 核、2560 MiB | 1 vCPU、1536 MiB |

- CPU 取 `cpu.max` 中 quota 除以 period 的整数部分，最少 1 vCPU。容器实际可用 CPU 时间仍由其配额限制。
- 内存取 `memory.max` 的字节数向下换算为 MiB，预留 1024 MiB 给 QEMU 及其他进程。剩余不足 130 MiB 时启动脚本报错退出。具体 Windows 版本及应用可能需要更多内存。
- 对应文件缺失、不可读或上限为 `max` 时，沿用该项环境变量或原镜像默认值。镜像自身的 CPU 数量检查、内存保护、显式 `SMP` 参数仍可能影响最终规格。

运行 `bash test.sh` 可检查换算和回退逻辑。新建实例后通过以下命令查看传给原入口的参数。

```sh
kubectl -n gzctf-challenges logs <Pod名称> | grep -F '[guest]'
```
