#!/usr/bin/env bash
set -Eeuo pipefail
umask 077
die() { echo "错误：$*" >&2; exit 1; }
set +x
conf=/etc/tsubasa/tun.env
unit=/etc/systemd/system/tsubasa.service
meta=/etc/tsubasa/node
mode=install
host='' name='' port=''
bin=/usr/local/bin/tsubasa-tun
lock_service() {
  exec 9>/run/tsubasa-install.lock
  flock -n 9 || die "已有安装或卸载正在运行，或缺少 flock"
}
if [[ ${1:-} == --uninstall && $# == 1 ]]; then
  [[ $EUID == 0 ]] || die "请使用 root 运行"
  lock_service
  [[ ! -L /etc/tsubasa ]] || die "配置目录是符号链接，已取消卸载"
  for path in "$unit" "$bin" "$conf" "$meta"; do
    [[ ! -L $path && ( ! -e $path || -f $path ) ]] || die "路径异常：$path"
  done
  if [[ ! -f $unit ]]; then
    [[ ! -e $bin && ! -e $conf && ! -e $meta ]] || die "缺少服务文件，保留剩余文件供手动检查"
    echo "未发现本脚本安装的 Tsubasa，无需卸载。"
    exit 0
  fi
  grep -Fxq "EnvironmentFile=$conf" "$unit" &&
    grep -Eq '^ExecStart=/usr/local/bin/tsubasa-tun -mode server -listen :[0-9]+ -tun-addr 10[.]9[.]0[.]1/24 -gateway -fec -obfs -streams$' "$unit" ||
    die "服务配置与本脚本不匹配，已取消卸载"
  [[ $(systemctl show -p FragmentPath --value tsubasa.service) == "$unit" ]] || die "服务来源异常"
  systemctl disable --now tsubasa.service
  state=$(systemctl show -p ActiveState --value tsubasa.service)
  [[ $state == inactive || $state == failed ]] || die "服务尚未停止，已保留文件"
  rm -f -- "$bin" "$conf" "$meta" "$unit"
  if [[ -d /etc/tsubasa ]]; then
    rmdir /etc/tsubasa 2>/dev/null || echo "已保留非空或无法移除的配置目录"
  fi
  systemctl daemon-reload
  echo "Tsubasa 已卸载。请自行检查防火墙和云安全组。"
  exit 0
fi
while (($#)); do
  case $1 in
    --uninstall) die "--uninstall 必须单独使用" ;;
    install) ;;
    --show-link|--verify) mode=$1 ;;
    --host|--name|--port)
      [[ -n ${2:-} ]] || die "$1 缺少参数"
      case $1 in
        --host) host=$2 ;;
        --name) name=$2 ;;
        --port) port=$2 ;;
      esac
      shift ;;
    *) die "用法：bash install.sh [--show-link | --verify | --uninstall] [--name 名称] [--host 地址] [--port 端口]" ;;
  esac
  shift
done
valid_port() { [[ $1 =~ ^[1-9][0-9]{0,4}$ ]] && ((10#$1 <= 65535)); }
ipv4() {
  local a b c d
  [[ $1 =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]] || return 1
  IFS=. read -r a b c d <<< "$1"
  ((10#$a <= 255 && 10#$b <= 255 && 10#$c <= 255 && 10#$d <= 255))
}
valid_host() {
  local label
  local -a labels
  if [[ $1 =~ ^[0-9.]+$ ]]; then ipv4 "$1"; return; fi
  [[ ${#1} -le 253 && $1 != *. && $1 == *.* && $1 != *..* ]] || return 1
  IFS=. read -ra labels <<< "$1"
  for label in "${labels[@]}"; do
    [[ $label =~ ^[a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?$ ]] || return 1
  done
}
encode() {
  local LC_ALL=C i char
  for ((i=0;i<${#1};i++)); do
    char=${1:i:1}
    case $char in
      [a-zA-Z0-9.~_-]) printf '%s' "$char" ;;
      *) printf '%%%02X' "'$char" ;;
    esac
  done
}
show_link() {
  local addr=$host url
  if [[ -z $addr ]]; then
    for url in https://api.ipify.org https://ipv4.icanhazip.com; do
      addr=$(curl -q -4fsS --noproxy '*' --max-time 6 --max-filesize 64 "$url" 2>/dev/null) || { addr=''; continue; }
      if ipv4 "$addr"; then break; fi
    done
    ipv4 "$addr" || { echo '无法获取公网 IPv4，请用 --show-link --host 公网IP 重试。' >&2; return 1; }
  fi
  printf 'Yamabiko 导入链接（包含密码，请勿分享）\n'
  printf 'tsubasa://%s@%s:%s?transport=udp&obfs=tls#%s\n' "$key" "$addr" "$port" "$(encode "$name")"
}
[[ -z $port ]] || valid_port "$port" || die "端口须为 1 到 65535 的整数"
[[ -z $host ]] || valid_host "$host" || die "请填写 IPv4 或域名，不含协议和端口"
[[ ! $name =~ [[:cntrl:]] ]] || die "名称不能含控制字符"
if [[ $mode == --show-link ]]; then
  [[ $EUID == 0 && -r $conf && -r $unit ]] || die "请在已安装本脚本服务的机器上以 root 运行"
  [[ -z $port ]] || die "--show-link 自动读取服务端口，请勿指定 --port"
  if [[ -f $meta ]]; then
    mapfile -t saved < "$meta"
    name=${name:-${saved[0]:-}}
    host=${host:-${saved[1]:-}}
  fi
  name=${name:-Tsubasa}
  [[ -z $host ]] || valid_host "$host" || die "保存的主机名无效"
  key=''
  while IFS= read -r line || [[ -n $line ]]; do
    if [[ $line =~ ^TSUBASA_PASSWORD=([a-fA-F0-9]{64})$ ]]; then key=${BASH_REMATCH[1]}; fi
  done < "$conf"
  [[ -n $key ]] || die "未找到本脚本生成的密码"
  while IFS= read -r line || [[ -n $line ]]; do
    if [[ $line == ExecStart=* && $line =~ [[:space:]]-listen[[:space:]]+:([0-9]+)([[:space:]]|$) ]]; then port=${BASH_REMATCH[1]}; fi
  done < "$unit"
  valid_port "$port" || die "无法识别服务端口"
  show_link || exit 1
  exit 0
fi
port=${port:-15300}
name=${name:-Tsubasa}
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
case $mode in
  --verify) fetch; echo "下载和校验通过，未安装。"; exit 0 ;;
  install) ;;
  *) die "用法：bash install.sh [--verify]" ;;
esac
[[ $EUID == 0 ]] || die "请使用 root 运行"
[[ -d /run/systemd/system && -c /dev/net/tun ]] || die "需要 systemd 和 /dev/net/tun"
lock_service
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
busy=$(ss -Hlun "sport = :$port")
[[ -z $busy ]] || die "UDP $port 已占用"
routes=$(ip -4 route show match 10.9.0.0/24)
[[ -z $(grep -v '^default ' <<< "$routes") ]] || die "10.9.0.0/24 与已有路由冲突"
[[ -z $(ip -4 route show root 10.9.0.0/24) ]] || die "隧道网段已占用"
fetch
key=$(openssl rand -hex 32)
rollback() {
  trap - ERR
  systemctl disable --now tsubasa.service >/dev/null 2>&1 || true
  rm -f -- "$unit" "$bin" "$conf" "$meta"
  rmdir /etc/tsubasa 2>/dev/null || true
  systemctl daemon-reload || true
  die "启动失败，已回滚安装文件。查看 journalctl -u tsubasa"
}
mkdir -m 700 /etc/tsubasa
trap rollback ERR
printf 'TSUBASA_PASSWORD=%s\n' "$key" > "$conf"
printf '%s\n%s\n' "$name" "$host" > "$meta"
install -D -m 755 "$tmp/$pkg/tsubasa-tun" "$bin"
cat > "$unit" <<UNIT
[Unit]
Description=Tsubasa 300.04
After=network-online.target
Wants=network-online.target

[Service]
EnvironmentFile=/etc/tsubasa/tun.env
ExecStart=/usr/local/bin/tsubasa-tun -mode server -listen :$port -tun-addr 10.9.0.1/24 -gateway -fec -obfs -streams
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
ss -Hlunp "sport = :$port" | grep -F "pid=$pid," >/dev/null
trap - ERR
echo "Tsubasa $version 已启动，监听 UDP $port。请核对防火墙和云安全组。"
show_link || echo "服务已安装，稍后可用 --show-link 查看链接。"
