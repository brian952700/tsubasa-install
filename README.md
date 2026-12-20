# Tsubasa 300.04 服务端一键安装

在新的 Debian / Ubuntu VPS 上部署单客户端网关。支持 Linux amd64、arm64，需要 root、systemd、TUN、curl、tar 和 flock。脚本按需通过 apt 安装 iproute2、iptables、openssl 等依赖。

## 安装

以 root 登录，确认没有占用 UDP 15300 和 10.9.0.0/24 网段。已有同名服务、程序或配置时脚本会退出，不会重置密码。

```bash
f=$(mktemp) && curl -fsSL https://raw.githubusercontent.com/brian952700/tsubasa-install/main/install.sh -o "$f" && bash "$f"
```

脚本从 [上游 300.04](https://github.com/AFK-in-RL/tsubasa/releases/tag/v300.04) 下载并核对固定 SHA256，只安装 tsubasa-tun。可先下载脚本并运行 `bash install.sh --verify`，仅校验下载包。使用前请阅读上游许可，商业用途需另行授权。

服务会启用 TUN、转发和 NAT，开启 FEC、obfs 和 TCP streams，随系统启动。脚本不修改入站防火墙。请在云安全组及主机防火墙允许客户端访问 UDP 15300，能限定来源时优先限定。服务启动检查只验证本机监听，仍须从客户端测试。

## 连接 Yamabiko

在服务器私密终端执行 `cat /etc/tsubasa/tun.env`，复制等号后的随机密码。不要将密码、配置或含密码的截图提交到 GitHub。

将下面内容保存为客户端 yamabiko.toml，替换密码和示例 IP。每台新服务器的密码都不同。示例适用于 [Yamabiko](https://github.com/AFK-in-RL/yamabiko) 300.04。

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

Windows 下运行 `yamabiko.exe -config yamabiko.toml`。Clash 或 v2rayN 使用本机 SOCKS5 127.0.0.1:1080。使用 TUN 时将 yamabiko.exe 设为直连以防回环。上面的 udp = false 只关闭 UDP 走 streams，UDP 仍通过隧道传输。

在客户端执行以下命令，检查返回的 IP 是否为 VPS 出口。

```bash
curl -x socks5h://127.0.0.1:1080 https://api.ipify.org
```

## 服务管理

```bash
systemctl status tsubasa
journalctl -u tsubasa -n 50 --no-pager
systemctl restart tsubasa
systemctl disable --now tsubasa
```

最后一行会停止服务并取消开机自启，保留配置。恢复请执行 `systemctl enable --now tsubasa`。
