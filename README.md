# sysinfo

Linux 系统信息一键采集脚本。无外部依赖，命令缺失自动降级，兼容 Debian/Ubuntu/CentOS/Rocky/Alpine。

## 一键使用（无需安装）

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/whgx/sysinfo/main/sysinfo.sh)
```

带参数（注意参数要放在 -s -- 之后）:

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/whgx/sysinfo/main/sysinfo.sh) -s -- --json
bash <(curl -fsSL https://raw.githubusercontent.com/whgx/sysinfo/main/sysinfo.sh) -s -- --public-ip
```

## 安装为常用命令（可选）

```bash
curl -fsSL https://raw.githubusercontent.com/whgx/sysinfo/main/install.sh | bash
```

安装后任意目录直接运行 `sysinfo`。

## 参数

| 参数 | 说明 |
|------|------|
| (无) | 人读报告，终端着色，管道输出自动去色 |
| `--json` | 机器可读 JSON 输出 |
| `--public-ip` | 额外查询公网 IP（最多等 3 秒） |
| `--no-color` / `--color` | 强制禁用/启用颜色 |
| `--help` | 帮助 |

## 采集内容

主机 / 系统 / CPU（核数、型号、使用率、温度、负载）/ 内存（精确算法）/ 磁盘 / 网络（本机IP、网关、可选公网IP）/ Top 5 进程
