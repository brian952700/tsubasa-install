# Tsubasa · 服务端安装与更新

**安装完成后，在 VPS 的 root 终端输入 `ts` 打开管理菜单。** 已有服务器想保留当前核心，直接使用「③」的仅更新菜单命令。

## ① 一键安装（普通 VPS 和 NAT 机通用）

使用 **root** 在新的 Debian / Ubuntu VPS 上安装上游最新稳定版。默认端口为 **UDP 15300**。安装分六步显示进度，完成后会列出服务状态、节点地址和导入链接。

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/brian952700/tsubasa-install/main/install.sh)
```

- **普通 VPS** 直接安装，默认监听 UDP 15300。
- **疑似 NAT** 在终端提示填写公网 IPv4 或域名、公网 UDP 映射端口和内部监听端口。请先在服务商面板建立 UDP 映射。若无需映射，在地址栏输入 `direct`。

已有安装请用 `ts` → **12** 更新管理脚本，再运行 `ts` → **14** 设置映射，无需重装。

## ② 一键更新

以 **root** 更新正在运行的服务及本地菜单。即使核心相同也会补装或刷新 `ts`，无需重启相同的核心。保留端口、密码、节点名称和地址设置，重启时会短暂断线。跨版本更新前请确认客户端兼容，尤其是从 300.04 升级时。

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/brian952700/tsubasa-install/main/install.sh) --update
```

## ③ ts 管理菜单

```bash
ts
```

本地打开无需联网。首次升级旧菜单或补装 `ts`，以 root 执行下面这条命令。它只更新管理脚本，保留核心、服务状态和用户配置。升级后可用 **12** 再次更新管理脚本。

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/brian952700/tsubasa-install/main/install.sh) --update-menu
```

输入 `ts` 选择 **2** 即可查看双栈入口。旧版遇到含数字 `9` 的密码、端口、IP 或版本号时报错，请先用上方 `--update-menu` 命令更新，无需重置密码。

## ④ 查看 Yamabiko 节点导入链接

在已安装的 VPS 上执行。多用户模式默认显示 owner 的链接，查看全部启用账号的链接请用菜单第 2 项。只读取配置，不重装、不重启、不修改密码。

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/brian952700/tsubasa-install/main/install.sh) --show-link
```

> [!WARNING]
> 安装完成时也会显示 `tsubasa://` 链接。**链接包含完整密码**，请勿公开分享、截图或写入公开日志。

复制整条链接，在 **Yamabiko GUI → Settings** 的节点编辑区粘贴并保存。按界面提示重启核心，保留本机的 `socks-listen` 和 `control` 设置。

## ⑤ 一键卸载

> [!WARNING]
> 请在目标 VPS 上以 **root** 单独执行。**无需二次确认**，会立即断开连接并删除所有用户和节点密码。如需保留配置，请改用下方「服务管理」中的停止命令。

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/brian952700/tsubasa-install/main/install.sh) --uninstall
```

脚本会移除自己注册的菜单入口、停止服务、取消开机自启，删除服务文件、程序、`tun.env` 和 `node`，仅在配置目录为空时移除目录。系统依赖、防火墙和云安全组规则会保留，请按需关闭对应的 UDP 端口。

---

## 管理面板使用说明

菜单保存在本机，打开时无需访问 GitHub。若 `ts` 已被占用，脚本会保留原命令，请按安装提示使用 `/usr/local/bin/tsubasa-admin`。如果两个入口都被占用，可使用下面的远程命令。

### 菜单速查

面板显示核心版本、服务状态、开机自启、UDP 端口、用户数量和运行时间。新版按 1–14 排列。

> **升级后请按屏幕提示操作，尤其注意 7 是停止服务，13 是卸载。**

查看结果后按回车返回。更新和卸载完成后会退出菜单。

| 分区 | 编号与操作 |
| --- | --- |
| 用户管理 | **1** 添加用户 · **2** 查看用户与节点链接 · **3** 停用 / 启用用户 · **4** 重置用户密码 · **5** 删除用户 |
| 服务管理 | **6** 启动服务 · **7** 停止服务 · **8** 重启服务 · **9** 查看服务状态 · **10** 查看最近 50 条运行日志 |
| 系统管理 | **11** 更新协议核心 · **12** 更新管理脚本 · **13** 卸载 Tsubasa · **14** 修改端口与 NAT 映射 |
| 退出 | **0** 退出菜单，在编号选择页输入 0 返回 |

停止或重启服务会断开连接。修改账号和重启前请核对提示，输入 `yes` 确认。菜单卸载需输入 `uninstall`。上方的远程一键卸载命令仍然立即执行。

彩色终端以青色区分标题、绿色表示正常、黄色提示风险、红色标记异常或删除。想保留滚动记录、关闭清屏和颜色，可运行 `NO_COLOR=1 ts`。重定向输出及 `TERM=dumb` 自动使用纯文本。

### 远程打开菜单

在 VPS 的 SSH 终端用 root 执行。多用户功能需要支持 `-peers` 和 `-link` 的核心（如 312.25），旧版请先检查客户端兼容性并更新。

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/brian952700/tsubasa-install/main/install.sh) --menu
```

选 **1** 添加用户（如 `alice`），确认保存后会自动显示专属链接。选 **2** 直接列出用户、隧道 IP 和状态，每个启用账号下方按域名、IPv4 和 IPv6 分行显示可用的导入链接，停用账号隐藏链接。**链接含完整密码，请勿分享整页或截图。**

选 **3** 后，菜单根据账号当前状态提示停用或启用，输入 `yes` 才会执行。编号随列表变化，请以当前显示为准。重置密码后旧链接失效。链接和日志含敏感信息，请勿公开。从其他终端更新或卸载前请先退出菜单。

- 首次确认添加时切换为独立账号。共用一个 UDP 端口，最多 64 个账号（含停用账号和保留账号 owner）。修改账号会重启服务，所有用户短暂断线。
- 原密码归 owner，隧道地址固定为 10.9.0.2/24，菜单禁止修改该账号。原密码若曾共享，持有人仍可使用 owner。每台设备建议单独建号，使用对应链接重新导入，TUN 地址须与菜单一致。
- 用户表保存在 /etc/tsubasa/peers.toml，包含明文密码，请勿公开或手动改格式。多用户模式下请勿回退至不支持该配置的版本。

## 指定版本与回退

新安装时指定版本（示例为 300.04）

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/brian952700/tsubasa-install/main/install.sh) --version 300.04
```

将运行中的服务切换回指定版本

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/brian952700/tsubasa-install/main/install.sh) --update --version 300.04
```

默认跟随 [上游 Latest](https://github.com/AFK-in-RL/tsubasa/releases/latest)，仅在执行命令时检查。指定版本需提供对应架构的安装包和校验清单。更新时若程序内容相同则跳过重启。新程序重启失败或未通过本机 UDP 监听检查时，脚本会尝试恢复旧程序并重启。客户端握手失败需要手动回退。建议保留独立的 SSH 连接。

## 安装前检查

| 项目 | 要求 |
| --- | --- |
| 系统 | Linux amd64 或 arm64，使用 systemd，支持 `/dev/net/tun` |
| 工具 | Bash、curl、tar、flock。脚本按需通过 apt 补齐 iproute2、iptables、openssl 等依赖 |
| 网络 | 所选 UDP 端口未占用，`10.9.0.0/24` 与现有路由无冲突 |
| 防火墙 | 在云安全组和主机防火墙放行所选 UDP 端口，尽量限定客户端来源。脚本不会修改入站防火墙 |

脚本使用上游同一版本的 SHA256SUMS 清单校验安装包，缺少校验值或校验失败即退出，只安装 `tsubasa-tun`。检测到同名服务、程序或配置时会退出，保留现有安装。商业使用前请确认上游授权。

服务默认以单客户端网关模式运行，启用 TUN、转发、NAT、FEC、混淆和 TCP streams，并随系统启动。只想验证下载包时，可在安装命令末尾加上 `--verify`。

## NAT 机与独立 IPv6

假设服务商将公网 **203.0.113.9 的 UDP 25000** 转发到 VPS 的 **UDP 15300**。自动提示时依次输入 `203.0.113.9`、`25000`、`15300`，核对后按回车确认，输入 `n` 取消。公网端口必填，地址默认值可能只是出口 IP。若地址未探测到，请手填。无人值守安装可用下面的命令，请替换示例地址和端口。

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/brian952700/tsubasa-install/main/install.sh) --port 15300 --host 203.0.113.9 --public-port 25000
```

| 菜单 2 显示的入口 | 客户端连接地址 |
| --- | --- |
| 共享 IPv4 或指向它的域名 | `203.0.113.9:25000` |
| 探测到的独立公网 IPv6（示例） | `[2001:db8::9]:15300` |

- 脚本根据 IPv4 路由源地址是否属于私网或共享地址段判断。独立公网 IP 的云主机也可能触发提示，未识别的 NAT 机可加 `--nat`。请以商家面板为准，手动建立 UDP 映射并放行防火墙。仅提供 TCP 映射的机器无法使用此 IPv4 入口。
- 若使用域名且两种端口不同，请用只解析到映射 IPv4 的域名。独立 IPv6 请用单独的链接。即使内外端口相同，也可显式填写公网端口以启用 NAT 双栈链接。
- 菜单 **14** 中回车保留当前值，地址栏输入 `-` 恢复自动探测，公网端口栏输入 `-` 恢复跟随监听端口。只改公网信息不会重启服务。更改监听端口会短暂断线，重启检查失败时尝试回滚。保存后选 **2** 重新获取链接，原用户、密码和隧道地址不变。

指定 `--public-port` 后自动使用给定映射。标准输入不是终端或指定了 IPv6 地址时也会跳过自动提问。`--nat` 需要终端，不能与 `--direct` 或 `--non-interactive` 同用。

## 自定义节点

### 新安装时指定名称和端口

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/brian952700/tsubasa-install/main/install.sh) --name '东京 01' --port 23456
```

### IPv4 / IPv6 双栈入口

- 菜单 **2** 分别查询 IPv4 和 IPv6。一种查询失败时保留另一种结果。原来保存的域名会单独列出，已保存的 IP 优先用于对应地址族。停用用户不显示链接。
- 同一账号的两条链接使用相同密码和隧道地址，默认共用 UDP 端口，设置 NAT 映射后端口可不同。导入时选一条连接，切换线路时再换另一条。IPv6 地址会自动加方括号，例如 `[2001:db8::9]:15300`。
- 自动探测得到的是出口地址，不能证明入站可达。使用 IPv6 入口需要客户端网络可达、VPS 有公网 IPv6、服务监听 IPv6，且云安全组和主机防火墙允许对应的 IPv6 UDP 流量。NAT 或多出口环境请核对实际入口。
- 这里的双栈指客户端连接 VPS 的地址。保留原有 IPv4 隧道和路由，不自动配置 IPv6 隧道或 IPv6 出口。

### 查看链接时指定公网地址

手动指定入口会跳过自动查询。请把示例地址换成自己的公网 IPv6 或域名。

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/brian952700/tsubasa-install/main/install.sh) --show-link --host '2001:db8::9'
```

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/brian952700/tsubasa-install/main/install.sh) --show-link --host vpn.example.com --name '美国 01'
```

| 参数 | 用途 |
| --- | --- |
| `--name` | 节点名称，默认为 `Tsubasa`。含空格时请加引号 |
| `--interactive` / `--nat` | 强制使用原交互流程，先填监听端口，再填公网地址、映射端口，输入 `yes` 确认 |
| `--direct` | 强制普通 VPS 模式，不能与 `--public-port` 同用 |
| `--non-interactive` | 无人值守，跳过交互。未指定公网端口时跟随监听端口 |
| `--public-port` | IPv4 或域名的公网 UDP 端口，范围 1–65535。可在安装时保存或配合 `--show-link` 临时指定 |
| `--port` | 仅安装时使用。查看链接时自动读取服务端口 |
| `--host` | 公网 IPv4、IPv6 或域名，不含协议和端口。IPv6 可带方括号 |

安装时指定的名称、地址和可选公网端口保存在 `/etc/tsubasa/node`。查看链接时指定的值仅对本次输出生效。安装和 `--show-link` 在没有指定或保存地址时查询双栈。菜单需要临时限定一个入口时可运行 `ts --menu --host vpn.example.com`。自动查询使用 ipify 和 icanhazip，仅提供出口 IP，不传送账号密码。

## 客户端配置与验证

[下载 Yamabiko](https://github.com/AFK-in-RL/yamabiko/releases) · 导入链接包含 UDP 和 TLS 混淆设置，FEC 与 streams 由客户端全局配置控制。

<details>
<summary>手动配置 yamabiko.toml（已导入链接可跳过）</summary>

在服务器私密终端执行 `cat /etc/tsubasa/tun.env`，复制等号后的密码。替换下方密码、示例 IP 和端口。每台服务器使用独立密码。

```toml
password = "替换为随机密码"
exits = ["main=203.0.113.10:15300"]
active = "main"
transport = "udp"
socks-listen = "127.0.0.1:1080"
[fec]
enabled = true
[obfs]
enabled = true
prefix = "tls"
[streams]
tcp = true
udp = false
```

Windows 下运行 `yamabiko.exe -config yamabiko.toml`。Clash 或 v2rayN 可以通过本机 SOCKS5 接入。使用 TUN 时将 `yamabiko.exe` 设为直连，避免回环。`udp = false` 只关闭 UDP 走 streams，UDP 仍通过隧道传输。

</details>

服务启动检查只验证本机监听。请在客户端运行以下命令，确认返回的是 VPS 出口 IP。将 `1080` 换成实际的本地代理端口。

```bash
curl -x socks5h://127.0.0.1:1080 https://api.ipify.org
```

## 服务管理

| 操作 | 命令 |
| --- | --- |
| 查看状态 | `systemctl status tsubasa` |
| 查看最近 50 条日志 | `journalctl -u tsubasa -n 50 --no-pager` |
| 重启服务 | `systemctl restart tsubasa` |
| 停止服务并取消自启，保留配置 | `systemctl disable --now tsubasa` |
| 启动服务并恢复自启 | `systemctl enable --now tsubasa` |
