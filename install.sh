#!/usr/bin/env bash
set -Eeuo pipefail
umask 077
die() { echo "错误：$*" >&2; exit 1; }
version=300.04
case "$(uname -m)" in
  x86_64) arch=amd64; sum=d6d3a817e24f5a1f6e6ccf08e04dc22295f512fec466c1eb5865aa8566327be4 ;;
  aarch64|arm64) arch=arm64; sum=98233a4c1b4ea56b5404854577733ce1fd262a7a5e93eae5daa35ec4dea87dfd ;;
  *) die "仅支持 amd64 和 arm64" ;;
esac
pkg=tsubasa-$version-linux-$arch
fetch() {
  curl -fLsS --proto '=https' --proto-redir '=https' --retry 3 --connect-timeout 15 --max-time 180 \
    "https://github.com/AFK-in-RL/tsubasa/releases/download/v$version/$pkg.tar.gz" -o "$tmp/server.tgz"
  echo "$sum  $tmp/server.tgz" | sha256sum -c -
  tar -xzf "$tmp/server.tgz" -C "$tmp" "$pkg/tsubasa-tun"
  test -s "$tmp/$pkg/tsubasa-tun"
}
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
case ${1:-install} in
  --verify) fetch; echo "下载和校验通过，未安装。"; exit 0 ;;
  install) ;;
  *) die "用法：bash install.sh [--verify]" ;;
esac
[[ $EUID == 0 ]] || die "请使用 root 运行"
[[ -d /run/systemd/system && -c /dev/net/tun ]] || die "需要 systemd 和 /dev/net/tun"
bin=/usr/local/bin/tsubasa-tun
unit=/etc/systemd/system/tsubasa.service
conf=/etc/tsubasa/tun.env
exec 9>/run/tsubasa-install.lock
flock -n 9 || die "已有安装正在运行"
for path in "$bin" "$unit" /etc/tsubasa; do
  [[ ! -e $path && ! -L $path ]] || die "$path 已存在，保留原配置并退出"
done
if systemctl cat tsubasa.service &>/dev/null; then die "已有同名服务"; fi
if command -v apt-get >/dev/null; then
  missing=()
  for p in curl ca-certificates iproute2 iptables openssl; do
    dpkg-query -W -f='${Status}' "$p" 2>/dev/null | grep -qx 'install ok installed' || missing+=("$p")
  done
  if (( ${#missing[@]} )); then
    apt-get update
    DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends "${missing[@]}"
  fi
fi
for c in curl openssl ip ss iptables sha256sum tar systemctl; do
  command -v "$c" >/dev/null || die "缺少 $c"
done
busy=$(ss -Hlun 'sport = :15300')
[[ -z $busy ]] || die "UDP 15300 已占用"
routes=$(ip -4 route show match 10.9.0.0/24)
[[ -z $(grep -v '^default ' <<< "$routes") ]] || die "10.9.0.0/24 与已有路由冲突"
[[ -z $(ip -4 route show root 10.9.0.0/24) ]] || die "隧道网段已占用"
fetch
key=$(openssl rand -hex 32)
rollback() {
  trap - ERR
  systemctl disable --now tsubasa.service >/dev/null 2>&1 || true
  rm -f -- "$unit" "$bin" "$conf"
  rmdir /etc/tsubasa 2>/dev/null || true
  systemctl daemon-reload || true
  die "启动失败，已回滚安装文件。查看 journalctl -u tsubasa"
}
mkdir -m 700 /etc/tsubasa
trap rollback ERR
printf 'TSUBASA_PASSWORD=%s\n' "$key" > "$conf"
install -D -m 755 "$tmp/$pkg/tsubasa-tun" "$bin"
cat > "$unit" <<'UNIT'
[Unit]
Description=Tsubasa 300.04
After=network-online.target
Wants=network-online.target

[Service]
EnvironmentFile=/etc/tsubasa/tun.env
ExecStart=/usr/local/bin/tsubasa-tun -mode server -listen :15300 -tun-addr 10.9.0.1/24 -gateway -fec -obfs -streams
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
UNIT
chmod 644 "$unit"
systemctl daemon-reload
systemctl enable --now tsubasa.service
sleep 3
systemctl is-active --quiet tsubasa.service
pid=$(systemctl show -p MainPID --value tsubasa.service)
ss -Hlunp 'sport = :15300' | grep -F "pid=$pid," >/dev/null
trap - ERR
echo "Tsubasa $version 已启动，监听 UDP 15300。请核对防火墙和云安全组。"
echo "仅在私密终端查看客户端密码：cat $conf"
