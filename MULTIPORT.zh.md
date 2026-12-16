# GZCTF 多端口分支

本分支基于 [GZTimeWalker/GZCTF](https://github.com/GZTimeWalker/GZCTF) v1.10.1，保留官方署名和受限组件。修改记录见 [sibeix/GZCTF](https://github.com/sibeix/GZCTF/tree/feature/multi-port)。关于页面提供镜像对应的源代码链接，镜像内的 `/app/notices/` 提供许可证和声明。

## 替换官方镜像

升级前备份 PostgreSQL 和原有文件目录，记录原镜像的摘要。只替换 Compose 中应用服务的镜像，保留数据库、环境变量、端口、挂载、外部集群和网络配置。示例使用 `latest` 跟随分支发布。需要固定版本时，可使用 Docker Hub 上的版本标签或镜像摘要。

```yaml
services:
  gzctf:
    image: sibei/gzctf:latest
```

```sh
docker compose pull gzctf
docker compose up -d --no-deps gzctf
docker compose ps gzctf
docker compose logs --tail 100 gzctf
```

启动时应用会先执行官方 EF 迁移，再自动补齐分支需要的可空列。数据库账号需要能给表加列。单实例重建会短暂中断网页和代理连接，已经启动的外部题目容器无需重建。升级后先核对旧题目的主端口和已运行实例，再创建多端口题目进行测试。遇到异常，改回原镜像并只重建应用。官方 v1.10.1 忽略新增列，旧版只能显示主入口。先销毁多端口测试实例再回退，保留新列可以在重新升级时取回配置。若跨越其他官方版本，请另行核对对应官方迁移的回退要求。

## 后台配置

在管理后台进入比赛的题目编辑页。静态、动态容器题目保留原服务端口，在“额外 TCP 端口”填写如 `9090, 12000`。主端口和额外端口合计最多 16 个，范围 1–65535，不能重复。留空恢复单端口。题目镜像须在这些端口监听，容器外的入口由提供者自动分配。所有端口共用一个实例、配额、标识、续期和销毁操作。

- Kubernetes 直连使用同一 Pod 和同一 NodePort Service。每个端口消耗一个 NodePort，外部入口需要能访问集群的分配范围。
- Docker 直连使用同一容器上的独立随机主机端口。
- PlatformProxy 保留主入口原 URL。其余入口按实例启动时的顺序使用 `?entry=1`、`?entry=2` 等序号，WSRX 可分别映射。由 `multiport.1` 升级时，请刷新页面并重新复制带 `?port=` 的旧代理链接。直连地址和主入口不受影响。
- 选手界面在一个“实例入口”标题下逐行展示公开地址。每行可以单独复制，管理员测试容器和实例列表仍显示端口对应关系。
- 保存配置只影响新实例。已有实例按启动时的端口继续运行，重建后采用新配置。测试实例也遵循此规则。

## 接口与数据

`exposePort`、`entry` 和 `instanceEntry` 保持原义。后台更新与比赛导入导出增加 `additionalExposePorts`。更新时省略或传 null 保留原值，传空数组清空。多端口实例的创建和续期响应含 `entries`，题目详情含 `context.instanceEntries`。选手端每项为 `{ entry }`，管理端为 `{ port, entry }`。主入口在首位，直连使用分配后的地址，代理使用容器 GUID 和数组下标。

`Migrations/MultiPortSchema.cs` 只增加可空 PostgreSQL 整数数组。它按列检查，在一个事务内完成，不改写官方 `__EFMigrationsHistory`。官方健康检查逐条比较迁移记录，必须保持该记录与同一版本的上游一致。EF 模型快照包含这些字段，避免以后生成重复列。题目保存额外端口，实例独立保存内外端口的有序映射。未配置额外端口时直接调用原有管理器。多端口逻辑集中于 `Services/Container/PortPublication.cs`、`Provider/*PortHandler.cs` 和 `Utils/ChallengePorts.cs`。提供者只扩展当前启动请求中的端口，不能在单例上保存跨请求的端口列表。升级 Docker 或 Kubernetes SDK 时重点核对请求体和返回的端口映射。

## 合并上游与发布

[查看多端口分支尚未合并的官方提交](https://github.com/sibeix/GZCTF/compare/feature/multi-port...GZTimeWalker:develop)。比较页以本分支为基准，显示官方 `develop` 新增的提交。只想跟进正式版本时，在[官方仓库](https://github.com/GZTimeWalker/GZCTF)选择 **Watch → Custom → Releases**。同步 fork 的 `develop` 后，多端口分支仍需单独合并。

在干净的工作区切换到本分支并检查差异。以下命令不会发布或推送改动。

```sh
git switch feature/multi-port
git fetch --no-tags https://github.com/GZTimeWalker/GZCTF.git develop
git log --oneline HEAD..FETCH_HEAD
```

如确认要合并刚检查的提交，在下一次 fetch 前执行 `git merge FETCH_HEAD`。合并后按下方流程重新验证和打包。

保留 `develop` 作为上游基线，在 `feature/multi-port` 合并官方更新。只向自己的 origin 推送。若上游新增迁移，检查迁移顺序、快照及已部署的迁移历史，不要删除已上线的迁移。对比 `PROPRIETARY_COMPONENTS.md` 中的文件与上游版本，保持原样。

构建机需有 Git、匹配 `src/global.json` 的 .NET SDK、Node 24 或更高版本、pnpm、libpcap 和可运行 K3s 的 Docker。当前发布目标为 Linux amd64，Buildx 使用 `--load` 将构建结果加载到本地 Docker 镜像。构建脚本只打包提交内容，更新上游版本时同步更新 `scripts/multiport/Dockerfile` 的官方基础镜像版本和摘要。先提交改动，再从仓库根目录运行以下命令。

```sh
bash scripts/multiport/build.sh v1.10.1-multiport.3
```

脚本先运行前端检查、单元测试、完整本地集成测试和 Docker 直连、K3s 的容器回归测试，再发布 linux/amd64 并在本地构建镜像。任一命令失败即停止。构建保留官方运行时和健康检查。官方默认编译继续使用 ImageSharp 4 和相应的授权，分支脚本启用可选的 `UseSkiaSharp=true` 处理图片，保留 GIF，其他图片缩放并转换为 WebP。编解码结果可能有细微差别。此路径限制解码和输出各为 4000 万像素。

推送前在测试机用原镜像创建单端口实例，原地换镜像后复查入口，验证三个实际监听端口、保存、重启、清空及销毁。核对数据库迁移、头像、健康检查及版本信息。验收通过后再执行 `docker push sibei/gzctf:<新版本>`，发布新版本时使用新的不可混淆标签。构建脚本本身不推送镜像。
