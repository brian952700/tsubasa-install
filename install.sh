#!/usr/bin/env bash
tsubasa_main() {
set -Eeuo pipefail
umask 077
cyan='' green='' yellow='' red='' blue='' dim='' reset='' screen=''
if [[ -t 1 && ${TERM:-dumb} != dumb ]]; then
  if [[ -z ${NO_COLOR+x} ]]; then
    screen=$'\033[2J\033[H'
    cyan=$'\033[1;36m' green=$'\033[1;32m' yellow=$'\033[1;33m'
    red=$'\033[1;31m' blue=$'\033[1;34m' dim=$'\033[90m' reset=$'\033[0m'
  fi
fi
die() { printf '\n%s  [错误] %s%s\n' "$red" "$*" "$reset" >&2; exit 1; }
title() { printf '\n%s  TSUBASA   /   %s\n  ----------------------------------------%s\n' "$cyan" "$1" "$reset"; }
section() { printf '\n%s  -- %s%s\n' "$cyan" "$1" "$reset"; }
item() { printf '  %s%2s%s  %s%s%s\n' "$blue" "$1" "$reset" "${3:-}" "$2" "$reset"; }
ok() { printf '%s  [完成] %s%s\n' "$green" "$*" "$reset"; }
warn() { printf '%s  [提示] %s%s\n' "$yellow" "$*" "$reset"; }
step() { printf '\n  %s[%s/6]%s  %s\n' "$blue" "$1" "$reset" "$2"; }
quiet() {
  if ! "$@" >"$tmp/setup.log" 2>&1; then
    tail -n 20 "$tmp/setup.log" >&2
    die "依赖安装失败，请检查上面的软件源或包管理器错误"
  fi
}
service_info() {
  local enabled since now elapsed
  enabled=$(systemctl is-enabled tsubasa.service 2>/dev/null || :)
  case $enabled in
    enabled) enabled="${green}已开启" ;;
    disabled) enabled="${yellow}未开启" ;;
    *) enabled="${enabled:-未知}" ;;
  esac
  case $status in
    active) printf '  服务状态    %s运行中%s\n' "$green" "$reset" ;;
    inactive) printf '  服务状态    %s已停止%s\n' "$red" "$reset" ;;
    *) printf '  服务状态    %s%s%s\n' "$red" "${status:-未知}" "$reset" ;;
  esac
  printf '  开机自启    %s%s\n  监听端口    %s / UDP\n' "$enabled" "$reset" "$port"
  if [[ -n $public_port ]]; then printf '  公网映射    %s:%s / UDP\n' "${host:-自动}" "$public_port"; fi
  if [[ $status == active ]]; then
    since=$(systemctl show -p ActiveEnterTimestampMonotonic --value tsubasa.service 2>/dev/null || :)
    if [[ $since =~ ^[1-9][0-9]*$ && -r /proc/uptime ]]; then
      read -r now _ < /proc/uptime
      elapsed=$(( ${now%%.*} - since/1000000 ))
      printf '  运行时间    %d 天 %02d 小时 %02d 分\n' "$((elapsed/86400))" "$((elapsed/3600%24))" "$((elapsed/60%60))"
    fi
  fi
}
list_users() {
  local i n=0 count=0 tint label
  local -a endpoints families batches
  local has_peers=$multi user
  section '用户列表'
  if [[ ${1:-} == links ]]; then
    warn "链接包含密码，请勿截图或分享整页。"
    prepare_links || :
  fi
  for i in "${!users[@]}"; do
    n=$((n+1))
    if ((disabled[i])); then tint=$red; label=停用
    else tint=$green; label=启用; count=$((count+1)); fi
    printf '  %s%2d%s  %-16s 10.9.0.%-3s  %s%s%s\n' "$blue" "$n" "$reset" "${users[i]}" "${ips[i]}" "$tint" "$label" "$reset"
    if [[ ${1:-} == links ]]; then
      user=${users[i]}
      if ((disabled[i])); then
        printf '      已停用，隐藏链接\n'
      else
        print_links "$user" || warn "暂无可用链接"
      fi
      printf '\n'
    fi
  done
  printf '\n  共 %d 人 · 启用 %d · 停用 %d\n' "$n" "$count" "$((n-count))"
}
set +x
conf=/etc/tsubasa/tun.env
unit=/etc/systemd/system/tsubasa.service
meta=/etc/tsubasa/node
peers=/etc/tsubasa/peers.toml
check_service() {
  managed=0
  if grep -Fxq "UnsetEnvironment=TSUBASA_PASSWORD" "$unit" && grep -Fq " -peers $peers" "$unit"; then
    [[ -f $peers && ! -L $peers ]] && grep -Fxq '# tsubasa-install peers v1' "$peers" || die "用户文件异常"
    managed=1
  else
    grep -Fxq "EnvironmentFile=$conf" "$unit" && ! grep -Fq ' -peers ' "$unit" || die "服务配置不匹配"
  fi
    grep -Eq '^ExecStart=/usr/local/bin/tsubasa-tun -mode server -listen :[0-9]+ -tun-addr 10[.]9[.]0[.]1/24 -gateway -fec -obfs -streams( -peers /etc/tsubasa/peers[.]toml)?$' "$unit" ||
    die "服务配置与本脚本不匹配，已取消操作"
  [[ $(systemctl show -p FragmentPath --value tsubasa.service) == "$unit" ]] || die "服务来源异常"
}
  healthy() {
    local pid
    systemctl restart tsubasa.service || return 1
    sleep 3
    systemctl is-active --quiet tsubasa.service || return 1
    pid=$(systemctl show -p MainPID --value tsubasa.service) || return 1
    [[ $pid =~ ^[1-9][0-9]*$ ]] && ss -Hlunp "sport = :$port" | grep -F "pid=$pid," >/dev/null
  }

mode='' version=''
host='' name='' port='' public_port='' interactive=0 direct=0 unattended=0
bin=/usr/local/bin/tsubasa-tun
admin=/usr/local/bin/tsubasa-admin
shortcut=/usr/local/bin/ts
marker='# managed by brian952700/tsubasa-install v1'
owns_admin() {
  [[ -f $admin && ! -L $admin ]] && [[ $(sed -n '2p' "$admin") == "$marker" ]]
}
owns_shortcut() {
  [[ -L $shortcut && $(readlink "$shortcut") == "$admin" ]]
}
remove_admin() {
  if owns_admin; then
    if owns_shortcut; then rm -f -- "$shortcut"; fi
    rm -f -- "$admin"
  fi
}
register_admin() {
  local file
  if [[ -e $admin || -L $admin ]] && ! owns_admin; then
    echo "保留已有 $admin，请使用远程 --menu。"
    return 0
  fi
  file=$(mktemp "$admin.XXXXXXXX") || return 1
  # 输入可能是一次性管道。保存已解析的函数，避免重新下载或读取已耗尽的 $0。
  if ! {
    printf '%s\n' '#!/bin/bash' "$marker" &&
    declare -f tsubasa_main &&
    printf '%s\n' 'if (( $# == 0 )); then set -- --menu; fi' 'tsubasa_main "$@"'
  } > "$file" || ! bash -n "$file" || ! chmod 755 "$file" || ! mv -fT "$file" "$admin"; then
    rm -f -- "$file"
    return 1
  fi
  if ! owns_shortcut && ! command -v ts >/dev/null 2>&1 && [[ ! -e $shortcut && ! -L $shortcut ]]; then
    ln -s "$admin" "$shortcut" || echo "未能创建 ts"
  fi
  if owns_shortcut && [[ $(command -v ts || :) == "$shortcut" ]]; then
    ok "输入 ts 打开 Tsubasa 管理菜单。"
  else
    echo "ts 已占用或不在 PATH 中，请运行 $admin"
  fi
}
setup_admin() {
  register_admin || echo "本地菜单安装失败，仍可使用远程 --menu。"
}
lock_service() {
  exec 9>/run/tsubasa-install.lock
  flock -n 9 || die "已有安装或卸载正在运行，或缺少 flock"
}
if [[ ${1:-} == --update-menu && $# == 1 ]]; then
  [[ $EUID == 0 && -f $bin && -f $unit ]] || die "请在已安装的服务器用 root 执行"
  lock_service
  check_service
  if [[ -e $admin || -L $admin ]] && ! owns_admin; then die "已有同名文件，保留原文件"; fi
  register_admin || die "菜单更新失败"
  ok "管理脚本已更新，未重启核心。请重新打开菜单。"
  exit 0
fi
if [[ ${1:-} == --uninstall && $# == 1 ]]; then
  [[ $EUID == 0 ]] || die "请使用 root 运行"
  lock_service
  [[ ! -L /etc/tsubasa ]] || die "配置目录是符号链接，已取消卸载"
  for path in "$unit" "$bin" "$conf" "$meta"; do
    [[ ! -L $path && ( ! -e $path || -f $path ) ]] || die "路径异常：$path"
  done
  if [[ ! -f $unit ]]; then
    [[ ! -e $bin && ! -e $conf && ! -e $meta ]] || die "缺少服务文件，保留剩余文件供手动检查"
    remove_admin
    echo "未发现本脚本安装的 Tsubasa，无需卸载。"
    exit 0
  fi
  check_service
  systemctl disable --now tsubasa.service
  state=$(systemctl show -p ActiveState --value tsubasa.service)
  [[ $state == inactive || $state == failed ]] || die "服务尚未停止，已保留文件"
  if ((managed)); then rm -f -- "$peers"; fi
  rm -f -- "$bin" "$conf" "$meta" "$unit"
  remove_admin
  if [[ -d /etc/tsubasa ]]; then
    rmdir /etc/tsubasa 2>/dev/null || echo "已保留非空或无法移除的配置目录"
  fi
  systemctl daemon-reload
  ok "Tsubasa 已卸载。请自行检查防火墙和云安全组。"
  exit 0
fi
while (($#)); do
  case $1 in
    --uninstall) die "--uninstall 必须单独使用" ;;
    install|--menu|--show-link|--verify|--update)
      [[ -z $mode ]] || die "请只选择一种操作"
      mode=$1 ;;
    --version)
      [[ -z $version && ${2:-} =~ ^v?[0-9]+([.][0-9]+)+$ ]] || die "版本示例：--version 300.04"
      version=${2#v}
      shift ;;
    --direct) direct=1 ;;
    --non-interactive) unattended=1 ;;
    --interactive|--nat) interactive=1 ;;
    --host|--name|--port|--public-port)
      [[ -n ${2:-} ]] || die "$1 缺少参数"
      case $1 in
        --host) host=$2 ;;
        --name) name=$2 ;;
        --port) port=$2 ;;
        --public-port) public_port=$2 ;;
      esac
      shift ;;
    *) die "用法：bash install.sh [--menu | --show-link | --verify | --update | --uninstall] [--version 版本] [--name 名称] [--host 地址] [--port 监听端口] [--public-port 公网端口] [--interactive | --nat | --direct | --non-interactive]" ;;
  esac
  shift
done
mode=${mode:-install}
[[ $mode == install ]] || (( !interactive && !direct && !unattended )) || die "网络模式仅用于安装"
(( !interactive || (!direct && !unattended) )) || die "--nat 与 --direct 或 --non-interactive 冲突"
(( !direct )) || [[ -z $public_port ]] || die "--direct 不支持 --public-port"
[[ -z $public_port || $mode == install || $mode == --show-link ]] || die "--public-port 仅用于安装或查看链接"
if [[ $mode == --update || $mode == --verify ]]; then
  [[ -z $host$name$port ]] || die "此操作只支持 --version"
fi
[[ $mode != --show-link || -z $version ]] || die "查看链接时不能指定版本"
valid_port() { [[ $1 =~ ^[1-9][0-9]{0,4}$ ]] && ((10#$1 <= 65535)); }
ipv4() {
  local a b c d
  [[ $1 =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]] || return 1
  IFS=. read -r a b c d <<< "$1"
  ((10#$a <= 255 && 10#$b <= 255 && 10#$c <= 255 && 10#$d <= 255))
}
ipv6() {
  local v=$1 part tail
  local -a groups
  if [[ $v == *.* ]]; then
    tail=${v##*:}
    ipv4 "$tail" || return 1
    v=${v%:*}:0:0
  fi
  [[ $v == *:* && $v =~ ^[0-9a-fA-F:]+$ && $v != *:::* ]] || return 1
  [[ $v != :* || $v == ::* ]] && [[ $v != *: || $v == *:: ]] || return 1
  if [[ $v == *::* ]]; then
    [[ ${v#*::} != *::* ]] || return 1
  fi
  read -ra groups <<< "${v//:/ }"
  for part in "${groups[@]}"; do
    [[ ${#part} -le 4 ]] || return 1
  done
  if [[ $v == *::* ]]; then (( ${#groups[@]} < 8 )); else (( ${#groups[@]} == 8 )); fi
}
valid_host() {
  if [[ $1 == *:* ]]; then ipv6 "$1"; return; fi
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
public_address() {
  local family=$1 url value
  for url in "https://api${family}.ipify.org" "https://ipv${family}.icanhazip.com"; do
    if [[ $url == https://api4.ipify.org ]]; then url=https://api.ipify.org; fi
    value=$(curl -q "-${family}fsS" --noproxy '*' --proto '=https' --connect-timeout 3 --max-time 5 --max-filesize 64 "$url" 2>/dev/null) || continue
    if [[ $family == 4 ]]; then
      ipv4 "$value" || continue
    else
      ipv6 "$value" && [[ $value =~ ^[23] ]] || continue
    fi
    printf '%s' "$value"
    return 0
  done
  return 1
}
nat_hint() {
  local route
  suspect=0
  route=$(ip -4 route get 1.1.1.1 2>/dev/null) || return 0
  if [[ $route =~ [[:space:]]src[[:space:]](10\.|192\.168\.|172\.(1[6-9]|2[0-9]|3[01])\.|100\.(6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7])\.) ]]; then
    suspect=1
    warn "检测到内网或共享 IPv4，可能使用 NAT。请在服务商面板核对 UDP 公网地址和端口映射。"
  fi
}
# Keep the first two lines compatible with existing installs.
write_node() {
  printf '%s\n%s\n' "$name" "$1" || return 1
  if [[ -n $2 ]]; then printf '%s\n' "$2"; fi
}
ask_mapping() {
  local ans
  section 'UDP 监听与公网映射'
  echo '  回车保留默认值。输入 - 恢复自动地址或端口跟随。'
  echo '  IPv4 / 域名使用公网端口；独立 IPv6 直连使用监听端口。'
  read -rp "  VPS 监听端口 [$port]：" ans || return 1
  next_port=${ans:-$port}
  valid_port "$next_port" || { warn "监听端口须为 1 到 65535"; return 1; }
  read -rp "  公网 IPv4 或域名 [${host:-自动}]：" ans || return 1
  next_host=${ans:-$host}
  if [[ $next_host == - ]]; then next_host=''; fi
  [[ -z $next_host ]] || valid_host "$next_host" || { warn "地址无效，请勿包含协议或端口"; return 1; }
  read -rp "  公网 UDP 端口 [${public_port:-跟随监听端口}]：" ans || return 1
  next_public=${ans:-$public_port}
  if [[ $next_public == - ]]; then next_public=''; fi
  [[ -z $next_public ]] || valid_port "$next_public" || { warn "公网端口须为 1 到 65535"; return 1; }
  if [[ $next_host == *:* && -n $next_public ]]; then warn "独立 IPv6 使用监听端口，映射地址请用 IPv4 或域名"; return 1; fi
  printf '  地址 %s · 公网 UDP %s → VPS UDP %s\n' "${next_host:-自动}" "${next_public:-$next_port}" "$next_port"
  warn "映射和防火墙需自行在服务商及主机上配置。"
}
change_mapping() {
  local next_port next_host next_public answer busy old=$port
  if [[ -n $host_override ]]; then warn "请用 ts 重新打开菜单，不带临时 --host"; return; fi
  if [[ -L $meta || ( -e $meta && ! -f $meta ) ]]; then warn "配置文件路径异常"; return; fi
  nat_hint
  ask_mapping || return 0
  if [[ $next_port != "$port" ]]; then
    [[ $status == active ]] || { warn "请先启动服务再修改监听端口"; return; }
    busy=$(ss -Hlun "sport = :$next_port")
    [[ -z $busy ]] || { warn "UDP $next_port 已占用"; return; }
    warn "监听端口变化将重启服务，所有用户会短暂断线。"
  elif [[ $next_host == "$host" && $next_public == "$public_port" ]]; then
    echo "  配置未变化"; return
  else
    echo "  仅更新链接，不重启服务。"
  fi
  read -rp "  输入 yes 保存，其他输入取消：" answer || return 0
  [[ $answer == yes ]] || return 0
  write_node "$next_host" "$next_public" > "$tmpdir/node.next"
  if [[ $next_port == "$port" ]]; then
    mv -fT "$tmpdir/node.next" "$meta"
  else
    check_service
    cp -p "$unit" "$tmpdir/service.old"
    port=$next_port
    if ! sed -i "/^ExecStart=/s/ -listen :$old / -listen :$port /" "$unit" ||
       ! grep -Fq -- " -listen :$port " "$unit" ||
       ! systemctl daemon-reload || ! healthy || ! mv -fT "$tmpdir/node.next" "$meta"; then
      port=$old
      cp -p "$tmpdir/service.old" "$unit"
      systemctl daemon-reload
      healthy || die "已还原原服务文件，请检查服务日志"
      warn "端口切换失败，已恢复 UDP $port"
      return
    fi
  fi
  host=$next_host
  public_port=$next_public
  ok "已保存，选 2 获取新链接。原用户、密码和隧道 IP 保持不变。"
}

# Resolve once per screen. A command-line --host always overrides discovery.
prepare_links() {
  local v4='' v6='' domain='' addr family external
  endpoints=() families=() batches=()
  if [[ -n $host ]]; then
    if ipv4 "$host"; then v4=$host
    elif ipv6 "$host"; then v6=$host
    else domain=$host; fi
  fi
  if [[ -z $host || ( $mode == --menu && -z $host_override ) ]]; then
    if [[ -z $public_port || -z $domain ]]; then
      [[ -n $v4 ]] || v4=$(public_address 4) || v4=''
    fi
    [[ -n $v6 ]] || v6=$(public_address 6) || v6=''
  elif [[ -n $public_port && ( $mode == install || -z $host_override ) ]]; then
    [[ -n $v6 ]] || v6=$(public_address 6) || v6=''
  fi
  for family in 域名 IPv4 IPv6; do
    case $family in
      域名) addr=$domain ;;
      IPv4) addr=$v4 ;;
      IPv6) addr=$v6 ;;
    esac
    [[ -n $addr ]] || continue
    external=${public_port:-$port}
    if [[ $family == IPv6 ]]; then addr="[$addr]"; external=$port; fi
    addr="$addr:$external"
    if [[ $has_peers == 1 ]]; then
      local batch
      if ! batch=$(peer_link "$bin" "$peers" "$addr"); then
        warn "$family 链接生成失败"
        continue
      fi
      batches+=("$batch")
    fi
    endpoints+=("$addr")
    families+=("$family")
  done
  (( ${#endpoints[@]} )) || { warn "无法生成链接，请用 --host 指定公网地址"; return 1; }
}
print_links() {
  local account=$1 j who row uri tag found=0
  for j in "${!endpoints[@]}"; do
    tag=$name
    if ((has_peers)); then
      tag="$name-$account"
      uri=''
      while read -r who row; do
        if [[ $who == "$account" && $row == tsubasa://* ]]; then
          uri=${row%%#*}
          break
        fi
      done <<< "${batches[j]}"
      [[ -n $uri ]] || continue
    else
      uri="tsubasa://$key@${endpoints[j]}?transport=udp&obfs=tls"
    fi
    if (( ${#endpoints[@]} > 1 )); then tag="$tag-${families[j]}"; fi
    printf '  %s%s%s  %s\n%s#%s\n' "$cyan" "${families[j]}" "$reset" "${endpoints[j]}" "$uri" "$(encode "$tag")"
    found=1
  done
  ((found))
}
show_link() {
  local -a endpoints families batches
  local has_peers=0
  if grep -Fq " -peers $peers" "$unit"; then has_peers=1; fi
  prepare_links || return 1
  warn "导入链接包含密码，请仅交给账号本人"
  print_links "${user:-owner}"
}
[[ -z $public_port ]] || valid_port "$public_port" || die "公网端口无效"
[[ $mode != install || $host != *:* || -z $public_port ]] || die "公网映射请使用 IPv4 或域名"
host_override=$host
if [[ $host == \[*:*\] ]]; then host=${host:1:-1}; fi
[[ -z $port ]] || valid_port "$port" || die "端口须为 1 到 65535 的整数"
[[ -z $host ]] || valid_host "$host" || die "请填写 IPv4、IPv6 或域名，不含协议和端口"
[[ ! $name =~ [[:cntrl:]] ]] || die "名称不能含控制字符"
peer_link() {
  env -u TSUBASA_PASSWORD "$1" -mode server -listen ":$port" -tun-addr 10.9.0.1/24 -gateway -fec -obfs -streams -peers "$2" -link "$3"
}
menu() {
  local action user i idx ip ans line link multi=0
  local -a users=(owner) keys=("$key") ips=(2) disabled=(0)
  local header='# tsubasa-install peers v1'
  [[ -t 0 ]] || die "请在交互式终端运行菜单"
  local status op prompt current
  if grep -Fq " -peers $peers" "$unit"; then
    multi=1
    [[ -f $peers && ! -L $peers ]] || die "用户文件异常"
    users=() keys=() ips=() disabled=()
    {
      read -r line && [[ $line == "$header" ]] || die "非菜单管理的用户文件"
      while IFS= read -r line; do
        [[ $line =~ ^\[([a-z][a-z0-9_]{0,23})\]$ ]] || die "用户名格式异常"
        users+=("${BASH_REMATCH[1]}")
        read -r line && [[ $line =~ ^password\ =\ \"([0-9a-fA-F]{64})\"$ ]] || die "密码格式异常"
        keys+=("${BASH_REMATCH[1]}")
        read -r line && [[ $line =~ ^ips\ =\ \[\"10[.]9[.]0[.]([0-9]{1,3})\"\]$ ]] || die "地址格式异常"
        ips+=("${BASH_REMATCH[1]}")
        read -r line || die "用户文件不完整"
        case $line in
          '# enabled') disabled+=(0) ;;
          'refuse = "disabled"') disabled+=(1) ;;
          *) die "用户状态异常" ;;
        esac
      done
    } < "$peers"
    [[ ${users[0]:-} == owner && ${keys[0]} == "$key" ]] || die "原账号不一致"
  else
    [[ ! -e $peers && ! -L $peers ]] || die "已存在其他用户文件，保留并退出"
  fi
  tmpdir=$(mktemp -d /etc/tsubasa/.menu.XXXXXXXX)
  trap 'rm -rf -- "$tmpdir"' EXIT
  local again=0 n selected verb
  local -a verbs=('' 添加 列表 '停用 / 启用' 重置密码 删除)
  while :; do
    if ((again)); then read -rp "  按回车返回菜单…" ans || exit 0; fi
    again=1
    printf '%s' "$screen"
    status=$(systemctl is-active tsubasa.service 2>/dev/null || :)
    current=$("$bin" -version 2>/dev/null | head -n 1 || :)
    title '服务端管理'
    printf '  核心版本    %s%s%s\n' "$blue" "${current:-未知}" "$reset"
    service_info
    printf '  用户数量    %d / 64\n' "${#users[@]}"
    section '用户管理'
    item 1 添加用户
    item 2 '查看用户与节点链接（含密码）'
    item 3 '停用 / 启用用户'
    item 4 重置用户密码 "$yellow"
    item 5 删除用户 "$red"
    section '服务管理'
    item 6 启动服务
    item 7 停止服务 "$yellow"
    item 8 重启服务
    item 9 查看服务状态
    item 10 查看运行日志
    section '系统管理'
    item 11 更新协议核心
    item 12 更新管理脚本
    item 13 '卸载 Tsubasa' "$red"
    item 14 '修改端口与 NAT 映射' "$cyan"
    item 0 退出管理 "$dim"
    printf '\n'
    read -rp '  请选择 [0-14]：' action || exit 0
    case $action in
      0) exit 0 ;;
      14) change_mapping; continue ;;
      2) list_users links; continue ;;
      9) systemctl --no-pager --full status tsubasa.service || :; continue ;;
      10) journalctl -u tsubasa.service -n 50 --no-pager || warn "读取日志失败"; continue ;;
      6)
        if systemctl start tsubasa.service && systemctl is-active --quiet tsubasa.service; then ok "服务已运行"; else warn "启动失败，请查看日志"; fi
        continue ;;
      7)
        read -rp "  所有用户将断线，输入 yes 停止服务：" ans || exit 0
        if [[ $ans == yes ]]; then systemctl stop tsubasa.service && ok "已停止" || warn "停止失败"; fi
        continue ;;
      8)
        read -rp '  重启会中断连接，输入 yes 确认：' ans || exit 0
        if [[ $ans == yes ]]; then healthy && ok "服务已重启" || warn "重启检查失败，请查看日志"; fi
        continue ;;
      12)
        read -rp '  从仓库 main 下载并运行新版菜单，不重启核心。输入 yes 确认：' ans || exit 0
        [[ $ans == yes ]] || continue
        if ! curl -q -fsSL --proto '=https' --proto-redir '=https' --max-time 60 https://raw.githubusercontent.com/brian952700/tsubasa-install/main/install.sh -o "$tmpdir/admin.sh" ||
           ! grep -Fq 'if [[ ${1:-} == --update-menu' "$tmpdir/admin.sh" || ! bash -n "$tmpdir/admin.sh"; then
          warn "脚本下载或语法检查失败，保留现有菜单"; continue
        fi
        exec 9>&-
        bash "$tmpdir/admin.sh" --update-menu
        exit 0 ;;
      11|13)
        if [[ $action == 11 ]]; then
          op=--update
          prompt='  更新核心至最新稳定版，可能重启服务。输入 yes 确认：'
        else
          op=--uninstall
          prompt='  永久删除所有账号、密码、服务及菜单。输入 uninstall 确认：'
        fi
        read -rp "$prompt" ans || exit 0
        [[ ( $action == 11 && $ans == yes ) || ( $action == 13 && $ans == uninstall ) ]] || continue
        rm -rf -- "$tmpdir"
        trap - EXIT
        exec 9>&-
        ( tsubasa_main "$op" )
        exit 0 ;;
      1|[3-5]) [[ $status == active ]] || { warn "请先选择 6 启动服务"; continue; } ;;
      *) warn "请输入 0 到 14 的选项"; continue ;;
    esac
    verb=${verbs[action]}
    if [[ $action == 1 ]]; then
      read -rp '  新用户名（小写字母开头，可含数字和下划线，最多24位）：' user || exit 0
    else
      list_users
      read -rp "  $verb · 输入编号或用户名，0 返回：" user || exit 0
      [[ $user != 0 ]] || { again=0; continue; }
      if [[ $user =~ ^[1-9][0-9]?$ ]]; then
        selected=$user n=0
        for i in "${!users[@]}"; do
          n=$((n+1))
          if [[ $selected == "$n" ]]; then user=${users[i]}; break; fi
        done
      fi
    fi
    [[ $user =~ ^[a-z][a-z0-9_]{0,23}$ ]] || { warn "编号或用户名无效"; continue; }
    idx=''
    for i in "${!users[@]}"; do
      if [[ ${users[i]} == "$user" ]]; then idx=$i; fi
    done
    if [[ $action == 1 ]]; then
      [[ -z $idx && ${#users[@]} -lt 64 ]] || { warn "重名或已满"; continue; }
    else
      [[ -n $idx ]] || { warn "用户不存在"; continue; }
      [[ $user != owner ]] || { warn "保留原账号，不能修改"; continue; }
    fi
    if (( ! multi )); then warn "首次添加将启用独立账号，原密码归 owner，TUN 地址为 10.9.0.2/24。"; fi
    if [[ $action == 3 ]]; then
      if ((disabled[idx])); then verb=启用; else verb=停用; fi
    fi
    if [[ $action == 4 || $action == 5 ]]; then warn "旧链接将永久失效。"; fi
    read -rp "  确认$verb $user 并重启服务？输入 yes 继续：" ans || exit 0
    [[ $ans == yes ]] || { again=0; continue; }
    if [[ $action == 1 ]]; then
      for ((ip=3;ip<=65;ip++)); do
        [[ " ${ips[*]} " == *" $ip "* ]] || break
      done
      users+=("$user") ips+=("$ip") disabled+=(0)
      keynew=$(openssl rand -hex 32)
      keys+=("$keynew")
    else
      case $action in
        3) disabled[idx]=$((1 - disabled[idx])) ;;
        4) keys[idx]=$(openssl rand -hex 32) ;;
        5) unset 'users[idx]' 'keys[idx]' 'ips[idx]' 'disabled[idx]' ;;
      esac
    fi
    {
      echo "$header"
      for i in "${!users[@]}"; do
        printf '[%s]\npassword = "%s"\nips = ["10.9.0.%s"]\n' "${users[i]}" "${keys[i]}" "${ips[i]}"
        if ((disabled[i])); then echo 'refuse = "disabled"'; else echo '# enabled'; fi
      done
    } > "$tmpdir/new"
    peer_link "$bin" "$tmpdir/new" 127.0.0.1 >/dev/null || die "核心不支持该用户配置，请先 --update"
    cp -p "$unit" "$tmpdir/unit"
    if ((multi)); then cp -p "$peers" "$tmpdir/old"; fi
    mv "$tmpdir/new" "$peers"
    if (( ! multi )); then
      sed -i -e 's|^EnvironmentFile=.*|UnsetEnvironment=TSUBASA_PASSWORD|' -e "s| -streams$| -streams -peers $peers|" "$unit"
    fi
    if ! systemctl daemon-reload || ! healthy; then
      cp -p "$tmpdir/unit" "$unit"
      if ((multi)); then mv "$tmpdir/old" "$peers"; else rm -f -- "$peers"; fi
      systemctl daemon-reload
      healthy || die "恢复后服务异常，请检查日志"
      die "服务启动失败，已恢复原配置"
    fi
    multi=1
    ok "$verb $user 成功"
    if [[ $action == 1 ]] || [[ $action == 4 && ${disabled[idx]:-0} == 0 ]]; then
      show_link || warn "账号已保存，请稍后用选项 2 查看链接"
    fi
  done
}
if [[ $mode == --show-link || $mode == --menu ]]; then
  if [[ $mode == --menu ]]; then
    [[ -z $name$version && $EUID == 0 && ! -L /etc/tsubasa && ! -L $unit && ! -L $conf && ! -L $bin ]] || die "请用 root 运行 --menu，仅可附加 --host，并检查配置路径"
    lock_service
    check_service
  fi
  [[ $EUID == 0 && -r $conf && -r $unit ]] || die "请在已安装本脚本服务的机器上以 root 运行"
  [[ -z $port ]] || die "--show-link 自动读取服务端口，请勿指定 --port"
  if [[ -f $meta ]]; then
    mapfile -t saved < "$meta"
    name=${name:-${saved[0]:-}}
    host=${host:-${saved[1]:-}}
    public_port=${public_port:-${saved[2]:-}}
    [[ -z $public_port ]] || valid_port "$public_port" || die "保存的公网端口无效"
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
  if [[ $mode == --menu ]]; then menu; exit 0; fi
  user=owner
  show_link || exit 1
  exit 0
fi
if [[ $mode == install ]]; then title "服务端安装"; step 1 "检查系统环境"; fi
port=${port:-15300}
name=${name:-Tsubasa}
case "$(uname -m)" in
  x86_64) arch=amd64 ;;
  aarch64|arm64) arch=arm64 ;;
  *) die "仅支持 amd64 和 arm64" ;;
esac
releases=https://github.com/AFK-in-RL/tsubasa/releases
download() {
  curl -q -fsSL --proto '=https' --proto-redir '=https' --retry 3 --connect-timeout 15 --max-time 180 "$@"
}
fetch() {
  local url sum='' hash file
  if [[ -z $version ]]; then
    url=$(download -o /dev/null -w '%{url_effective}' "$releases/latest")
    version=${url##*/v}
    [[ $url == "$releases/tag/v$version" && $version =~ ^[0-9]+([.][0-9]+)+$ ]] || die "无法识别稳定版，请指定 --version"
  fi
  ok "目标版本 $version · $arch"
  if [[ $mode == install ]]; then step 5 "下载核心并校验 SHA-256"; fi
  pkg=tsubasa-$version-linux-$arch
  url=$releases/download/v$version
  download "$url/SHA256SUMS-$version" -o "$tmp/sums"
  while read -r hash file || [[ -n $hash ]]; do
    if [[ ${file#\*} == "$pkg.tar.gz" ]]; then
      [[ -z $sum && $hash =~ ^[[:xdigit:]]{64}$ ]] || die "校验清单异常"
      sum=$hash
    fi
  done < "$tmp/sums"
  [[ -n $sum ]] || die "未找到对应的 SHA-256"
  download "$url/$pkg.tar.gz" -o "$tmp/server.tgz"
  echo "$sum  $tmp/server.tgz" | sha256sum -c - >/dev/null || die "SHA-256 校验失败"
  tar -xzf "$tmp/server.tgz" -C "$tmp" "$pkg/tsubasa-tun"
  test -s "$tmp/$pkg/tsubasa-tun" || die "安装包缺少核心文件"
  ok "安装包校验通过"
}
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
case $mode in
  --verify) fetch; echo "下载和校验通过，未安装。"; exit 0 ;;
  install|--update) ;;
  *) die "用法：bash install.sh [--verify]" ;;
esac
[[ $EUID == 0 ]] || die "请使用 root 运行"
[[ -d /run/systemd/system && -c /dev/net/tun ]] || die "需要 systemd 和 /dev/net/tun"
lock_service
if [[ $mode == --update ]]; then
  for path in "$bin" "$unit" "$conf"; do
    [[ -f $path && ! -L $path ]] || die "缺少原安装或路径异常：$path"
  done
  check_service
  [[ ! -L /etc/tsubasa ]] || die "配置路径异常"
  systemctl is-active --quiet tsubasa.service || die "请先启动原服务"
  port=$(sed -nE 's/^ExecStart=.* -listen :([0-9]+) .*/\1/p' "$unit")
  valid_port "$port" || die "无法识别端口"
  fetch
  if ((managed)); then
    peer_link "$tmp/$pkg/tsubasa-tun" "$peers" 127.0.0.1 >/dev/null || die "目标版本无法读取用户配置，取消更新"
  fi
  if cmp -s "$bin" "$tmp/$pkg/tsubasa-tun"; then
    setup_admin
    echo "已经是目标版本，无需重启。"
    exit 0
  fi
  stage=$(mktemp -d /usr/local/bin/.tsubasa.XXXXXXXX)
  trap 'rm -rf -- "$tmp" "$stage"' EXIT
  install -m 755 "$tmp/$pkg/tsubasa-tun" "$stage/new"
  cp -p "$bin" "$stage/old"
  mv -f "$stage/new" "$bin"
  if ! healthy; then
    trap 'rm -rf -- "$tmp"' EXIT
    mv -f "$stage/old" "$bin" || die "请手动恢复 $stage/old"
    rmdir "$stage"
    healthy || die "已恢复旧程序，服务异常，请检查 journalctl -u tsubasa"
    die "更新失败，已回滚并重启旧版本"
  fi
  setup_admin
  ok "已更新至 $version，原端口和凭据保持不变。"
  exit 0
fi
for path in "$bin" "$unit" /etc/tsubasa; do
  [[ ! -e $path && ! -L $path ]] || die "$path 已存在，保留原配置并退出"
done
if systemctl cat tsubasa.service &>/dev/null; then die "已有同名服务"; fi
ok "系统环境正常"
step 2 "准备必要依赖"
if command -v apt-get >/dev/null; then
  missing=()
  for p in curl ca-certificates iproute2 iptables openssl; do
    dpkg-query -W -f='${Status}' "$p" 2>/dev/null | grep -qx 'install ok installed' || missing+=("$p")
  done
  if (( ${#missing[@]} )); then
    quiet apt-get update
    quiet env DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends "${missing[@]}"
  fi
fi
for c in curl openssl ip ss iptables sha256sum tar systemctl; do
  command -v "$c" >/dev/null || die "缺少 $c"
done
ok "依赖就绪"
auto_network() {
  local ans detected v6
  if ((direct)); then ok "普通 VPS 模式 · UDP $port"; return; fi
  nat_hint
  if ((interactive)); then
    [[ -t 0 ]] || die "交互安装需要终端"
    ask_mapping || die "未完成端口设置"
    port=$next_port host=$next_host public_port=$next_public
    read -rp "  输入 yes 继续安装：" ans || exit 1
    [[ $ans == yes ]] || exit 0
    return
  fi
  if [[ -n $public_port ]]; then ok "使用指定的公网 UDP $public_port → $port"; return; fi
  if ((!suspect)); then ok "未检测到内网 IPv4，按普通 VPS 安装 · UDP $port"; return; fi
  if ((unattended)) || [[ ! -t 0 || $host == *:* ]]; then
    warn "沿用指定配置，公网端口跟随监听端口。可用 ts 第 14 项调整。"
    return
  fi
  section '疑似 NAT · 请对照服务商的 UDP 映射'
  detected=$host
  if [[ -z $detected ]]; then detected=$(public_address 4) || detected=''; fi
  echo '  出口地址可能与入口不同。若无需端口映射，输入 direct 按普通 VPS 安装。'
  read -rp "  公网 IPv4 或域名 [${detected:-必填}]：" ans || exit 1
  if [[ $ans == direct ]]; then return; fi
  host=${ans:-$detected}
  [[ -n $host && $host != *:* ]] && valid_host "$host" || die "请填写公网 IPv4 或域名"
  read -rp "  公网 UDP 映射端口 [必填]：" public_port || exit 1
  valid_port "$public_port" || die "映射端口须为 1 到 65535"
  read -rp "  内部监听端口 [$port]：" ans || exit 1
  port=${ans:-$port}
  valid_port "$port" || die "监听端口须为 1 到 65535"
  echo "  公网入口 $host:$public_port → VPS UDP $port"
  if v6=$(public_address 6); then echo "  IPv6 直连候选 [$v6]:$port"; fi
  read -rp "  确认安装？[Y/n] " ans || exit 1
  case $ans in ''|y|Y|yes|YES) ;; *) exit 0 ;; esac
}
auto_network
step 3 "检查端口与路由"
busy=$(ss -Hlun "sport = :$port")
[[ -z $busy ]] || die "UDP $port 已占用"
routes=$(ip -4 route show match 10.9.0.0/24)
[[ -z $(grep -v '^default ' <<< "$routes") ]] || die "10.9.0.0/24 与已有路由冲突"
[[ -z $(ip -4 route show root 10.9.0.0/24) ]] || die "隧道网段已占用"
ok "UDP $port 可用，隧道网段无冲突"
step 4 "解析发行版本"
fetch
step 6 "安装并验证服务"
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
write_node "$host" "$public_port" > "$meta"
install -D -m 755 "$tmp/$pkg/tsubasa-tun" "$bin"
cat > "$unit" <<UNIT
[Unit]
Description=Tsubasa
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
systemctl enable --now tsubasa.service --quiet
sleep 3
systemctl is-active --quiet tsubasa.service
pid=$(systemctl show -p MainPID --value tsubasa.service)
ss -Hlunp "sport = :$port" | grep -F "pid=$pid," >/dev/null
trap - ERR
status=active
title '安装完成'
ok "Tsubasa $version 已启动"
service_info
setup_admin
show_link || warn "服务已安装，稍后可用 --show-link 查看链接"
warn "请保管好链接，并检查防火墙和云安全组是否允许 UDP $port。"
}
tsubasa_main "$@"
