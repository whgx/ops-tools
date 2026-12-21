# ops-tools

个人运维工具集。每个脚本零外部依赖（纯 bash + 系统自带命令），命令缺失自动降级，兼容 Debian/Ubuntu/CentOS/Rocky/Alpine。

## 一键安装全部

```bash
curl -fsSL https://raw.githubusercontent.com/whgx/ops-tools/main/install.sh | bash
```

安装到 `~/.local/bin/`（可用环境变量 `OPS_TOOLS_DIR` 覆盖），装完即可直接敲命令。
只装部分工具：

```bash
curl -fsSL https://raw.githubusercontent.com/whgx/ops-tools/main/install.sh | bash -s -- sysinfo net-diag
```

不安装、单次执行任意脚本：

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/whgx/ops-tools/main/<脚本名>.sh)
```

## 工具清单

| 命令 | 功能 | 快速示例 |
|------|------|----------|
| `sysinfo` | 系统信息总览（CPU/内存/磁盘/网络/Top进程/温度） | `sysinfo --json` |
| `port-check` | 端口监听与连通性检查 | `port-check -t 10.0.0.1:22,80` |
| `net-diag` | 网络一键诊断（接口→网关→DNS→外网） | `net-diag -t example.com` |
| `svc-status` | 服务状态一览（systemd/OpenRC/sysvinit 自动识别） | `svc-status -f` |
| `log-clean` | 日志清理（默认 dry-run，走废纸篓） | `log-clean /var/log --days 30 --apply` |
| `file-find` | 大文件/最近改动扫描（只读） | `file-find /data --size 100M` |
| `disk-usage` | 磁盘占用分析（目录聚合+条形图） | `disk-usage /var -d 2 -t 100M` |
| `backup` | 目录打包备份 + 保留策略轮转 | `backup /etc/nginx /backup --keep 10` |

## 各工具用法

### sysinfo — 系统信息采集

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/whgx/ops-tools/main/sysinfo.sh)
bash <(curl -fsSL https://raw.githubusercontent.com/whgx/ops-tools/main/sysinfo.sh) -s -- --json
bash <(curl -fsSL https://raw.githubusercontent.com/whgx/ops-tools/main/sysinfo.sh) -s -- --public-ip
```

| 参数 | 说明 |
|------|------|
| (无) | 人读报告，终端着色，管道输出自动去色 |
| `--json` | 机器可读 JSON 输出 |
| `--public-ip` | 额外查询公网 IP（最多等 3 秒） |
| `--no-color` / `--color` | 强制禁用/启用颜色 |
| `--help` | 帮助 |

### port-check — 端口检查

```bash
port-check                    # 列出本机所有监听端口
port-check -p 22,80,443       # 检查本机端口是否被监听
port-check -t host:22,80      # 检查远程主机端口连通性（零依赖，bash /dev/tcp 优先）
```

### net-diag — 网络诊断

```bash
net-diag                      # 接口→网关→DNS→外网 四步诊断 + 公网IP
net-diag -t example.com       # 额外做路由追踪
```

### svc-status — 服务状态

```bash
svc-status                    # 全部服务（失败标红、enabled但dead标黄）
svc-status -f                 # 只看失败服务
svc-status nginx              # 单个服务详情
```

### log-clean — 日志清理

```bash
log-clean /var/log --days 30            # 预览模式（默认，只列清单和总大小）
log-clean /var/log --days 30 --apply    # 实际清理
```

安全设计：默认 dry-run；删除走废纸篓（trash/gio）；拒绝 `/`、`/etc`、`$HOME` 等危险路径；无废纸篓工具时需二次输入 `yes`。

### file-find — 文件扫描

```bash
file-find /data --top 20          # 最大的 20 个文件
file-find /data --size 100M       # 大于 100MB 的文件
file-find /data --mtime 1         # 最近 1 天改动的文件
```

只读扫描，不修改任何文件。

### disk-usage — 磁盘占用分析

```bash
disk-usage                    # 当前目录一级子目录占用排序
disk-usage /var               # 指定目录
disk-usage /var -d 2          # 展开两级
disk-usage /var -t 100M       # 只看大于 100MB 的条目
disk-usage --df               # 各挂载点整体使用一览（条形图，>=90% 标红）
```

目录聚合输出大小 + 百分比条形图，快速定位吃空间的大文件夹。只读扫描。

### backup — 目录备份

```bash
backup /etc/nginx /backup --keep 10   # 备份到指定目录，保留 10 份
backup /var/www/app --keep 7          # 备份到同级 <目录名>-backups/
```

自动排除 `node_modules/.git/cache` 等；本次备份成功后才轮转删除最旧备份。

## 仓库结构

```
ops-tools/
├── sysinfo.sh      # 系统信息采集
├── port-check.sh   # 端口检查
├── net-diag.sh     # 网络诊断
├── svc-status.sh   # 服务状态
├── log-clean.sh    # 日志清理
├── file-find.sh    # 文件扫描
├── disk-usage.sh   # 磁盘占用分析
├── backup.sh       # 目录备份
├── install.sh      # 多工具安装器
└── README.md
```

后续新增工具按「单文件脚本 + install.sh 注册 + README 清单登记」三步组织。
