#!/usr/bin/env bash
# Debian / Ubuntu 远程机器初始化:Zsh + Oh My Zsh、tmux、Ghostty 兼容、常用工具、自动安全更新。
#
#   bash <(curl -fsSL https://raw.githubusercontent.com/kaiwenyao/customization_config/master/init-server.sh)
#
# 可重复执行;已有的配置会被改名备份,不会被删除。Neovim 开发环境由 install.sh 负责。

set -Eeuo pipefail
umask 022 # 组可写的目录会被 zsh 的 compaudit 判为不安全

readonly REPO_URL="https://github.com/kaiwenyao/customization_config.git"
readonly REPO_DIR="${CUSTOMIZATION_CONFIG_DIR:-$HOME/customization_config}"
readonly OMZ_DIR="$HOME/.oh-my-zsh"
readonly OMZ_URL="https://github.com/ohmyzsh/ohmyzsh.git"
readonly ZSH_PLUGIN_URL="https://github.com/zsh-users" # 后接插件名
readonly ZSH_PLUGINS=(zsh-autosuggestions zsh-syntax-highlighting)

readonly BASE_PACKAGES=(git curl ca-certificates tmux ncurses-bin unattended-upgrades)
readonly SHELL_PACKAGES=(zsh)
readonly TOOL_PACKAGES=(fzf ripgrep bat btop ncdu jq) # 可选,单个装不上只警告

readonly AUTO_UPGRADES_CONF="/etc/apt/apt.conf.d/20auto-upgrades"
# sshd 对同一选项取最先读到的值,所以要排在 50-cloud-init.conf 等文件前面。
readonly SSHD_DROPIN="/etc/ssh/sshd_config.d/00-customization.conf"

BACKUP_SUFFIX=".bak.$(date +%Y%m%d-%H%M%S)"
readonly BACKUP_SUFFIX

IS_MINIMAL=0
SHOULD_HARDEN_SSH=0
BACKUPS=()

# --- 输出 ---

log() { printf '\033[1;32m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[警告]\033[0m %s\n' "$*" >&2; }
die() {
  printf '\033[1;31m[错误]\033[0m %s\n' "$*" >&2
  exit 1
}

on_error() {
  local exit_code=$? line=$1 failed_command=$2
  printf '\033[1;31m[错误]\033[0m 第 %s 行执行失败(退出码 %s):%s\n' \
    "$line" "$exit_code" "$failed_command" >&2
}

usage() {
  cat <<'USAGE'
用法: init-server.sh [选项]

初始化 Debian / Ubuntu 远程机器。

选项:
  --minimal      只装 tmux、Ghostty 兼容和自动安全更新,不装 Zsh 和小工具(适合 K8s 节点)
  --harden-ssh   禁用 SSH 密码登录(要求当前用户已配置好公钥)
  -h, --help     显示本帮助

环境变量:
  CUSTOMIZATION_CONFIG_DIR   仓库克隆位置,默认 ~/customization_config
USAGE
}

# --- 小工具 ---

has() { command -v "$1" >/dev/null 2>&1; }

as_root() {
  if [ "$(id -u)" -eq 0 ]; then
    "$@"
  else
    sudo "$@"
  fi
}

is_installed() {
  [ "$(dpkg-query -W -f '${db:Status-Status}' "$1" 2>/dev/null)" = "installed" ]
}

all_installed() {
  local package
  for package in "$@"; do is_installed "$package" || return 1; done
}

# 新机器首次开机时,后台的自动更新常占着 apt 锁,所以等一等。
apt_install() {
  as_root env DEBIAN_FRONTEND=noninteractive \
    apt-get -o DPkg::Lock::Timeout=300 install -y --no-install-recommends "$@"
}

backup_path() {
  local path=$1
  [ -e "$path" ] || [ -L "$path" ] || return 0
  mv "$path" "$path$BACKUP_SUFFIX"
  BACKUPS+=("$path$BACKUP_SUFFIX")
}

copy_config() {
  local src=$1 dest=$2
  if [ ! -L "$dest" ] && cmp -s "$src" "$dest"; then
    log "$dest 和仓库内容一致,跳过"
    return 0
  fi
  backup_path "$dest"
  cp "$src" "$dest"
  log "复制 $src -> $dest"
}

# 克隆仓库,已存在则更新。
clone_or_pull() {
  local url=$1 dest=$2
  if [ -d "$dest/.git" ]; then
    git -C "$dest" pull --quiet --ff-only || warn "更新 $dest 失败,继续使用当前内容。"
  elif [ -e "$dest" ]; then
    die "$dest 已存在但不是 git 仓库,请先移走它。"
  else
    git clone --quiet --depth 1 "$url" "$dest" || die "克隆失败:$url"
  fi
}

# --- 步骤 ---

parse_args() {
  while [ $# -gt 0 ]; do
    case "$1" in
      --minimal) IS_MINIMAL=1 ;;
      --harden-ssh) SHOULD_HARDEN_SSH=1 ;;
      -h | --help)
        usage
        exit 0
        ;;
      *)
        usage >&2
        die "未知参数:$1"
        ;;
    esac
    shift
  done
}

check_platform() {
  [ "$(uname -s)" = "Linux" ] || die "本脚本只支持 Linux,请在远程机器上执行。"
  [ -r /etc/os-release ] || die "找不到 /etc/os-release,无法识别发行版。"
  local os_ids
  # shellcheck disable=SC1091
  os_ids="$(. /etc/os-release && echo "${ID:-} ${ID_LIKE:-}")"
  case " $os_ids " in
    *" debian "* | *" ubuntu "*) ;;
    *) die "只支持 Debian / Ubuntu 系发行版,当前是:$os_ids" ;;
  esac
}

check_privileges() {
  # sudo bash init-server.sh 会把配置装给错误的用户。
  if [ "$(id -u)" -eq 0 ] && [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != "root" ] &&
    [ "$HOME" != "$(getent passwd root | cut -d: -f6)" ]; then
    die "不要用 sudo 运行本脚本。请直接以 $SUDO_USER 身份执行,脚本会在需要时自己调用 sudo。"
  fi
  [ "$(id -u)" -eq 0 ] && return 0
  has sudo || die "当前不是 root 且没有 sudo,请用 root 执行或先安装 sudo。"
  log "需要 sudo 权限来安装软件包"
  sudo -v || die "获取 sudo 权限失败。"
}

# 放在最前面检查:没有公钥时在改动系统之前就退出。
# 带 command= 的行不算:云镜像常用它在 root 的 authorized_keys 里放一句"请改用 ubuntu 登录"。
check_ssh_prerequisites() {
  [ "$SHOULD_HARDEN_SSH" -eq 1 ] || return 0
  has sshd || [ -x /usr/sbin/sshd ] || die "没有安装 openssh-server,无法使用 --harden-ssh。"
  local keys_file="$HOME/.ssh/authorized_keys"
  grep -v 'command=' "$keys_file" 2>/dev/null | ssh-keygen -l -f - >/dev/null 2>&1 ||
    die "$keys_file 里没有可用的公钥,禁用密码登录会把你锁在外面。请先在本地执行 ssh-copy-id。"
}

install_packages() {
  local wanted=("${BASE_PACKAGES[@]}")
  if [ "$IS_MINIMAL" -eq 0 ]; then wanted+=("${SHELL_PACKAGES[@]}" "${TOOL_PACKAGES[@]}"); fi
  if all_installed "${wanted[@]}"; then
    log "系统软件包都已安装,跳过"
    return 0
  fi

  log "安装系统软件包"
  as_root apt-get update || warn "apt-get update 有报错,继续尝试安装。"
  apt_install "${BASE_PACKAGES[@]}" || die "apt 安装软件包失败,请检查网络和软件源后重试。"
  [ "$IS_MINIMAL" -eq 0 ] || return 0

  apt_install "${SHELL_PACKAGES[@]}" || die "安装 zsh 失败。"
  apt_install "${TOOL_PACKAGES[@]}" && return 0
  local package
  for package in "${TOOL_PACKAGES[@]}"; do # 有一个装不上就整批失败,所以改成逐个装
    apt_install "$package" || warn "$package 安装失败,已跳过。"
  done
}

enable_auto_upgrades() {
  log "开启自动安全更新(不会自动重启机器)"
  printf '%s\n' \
    'APT::Periodic::Update-Package-Lists "1";' \
    'APT::Periodic::Unattended-Upgrade "1";' |
    as_root tee "$AUTO_UPGRADES_CONF" >/dev/null
}

sync_repo() {
  log "同步配置仓库 $REPO_DIR"
  clone_or_pull "$REPO_URL" "$REPO_DIR"
  local file
  for file in tmux/tmux.conf zsh/zshrc ghostty/xterm-ghostty.terminfo; do
    [ -f "$REPO_DIR/$file" ] || die "仓库里缺少 $file"
  done
}

# 装到系统目录,这样 sudo 之后的 root 也能用。
install_ghostty_terminfo() {
  if infocmp xterm-ghostty >/dev/null 2>&1; then
    log "系统已认识 xterm-ghostty,跳过"
    return 0
  fi
  log "安装 Ghostty 的 terminfo"
  as_root tic -x "$REPO_DIR/ghostty/xterm-ghostty.terminfo" ||
    warn "terminfo 安装失败,从 Ghostty 登录时可能显示错乱。"
}

setup_zsh() {
  [ "$IS_MINIMAL" -eq 0 ] || return 0
  log "安装 Oh My Zsh 和插件"
  clone_or_pull "$OMZ_URL" "$OMZ_DIR"
  local plugin
  for plugin in "${ZSH_PLUGINS[@]}"; do
    clone_or_pull "$ZSH_PLUGIN_URL/$plugin.git" "$OMZ_DIR/custom/plugins/$plugin"
  done
  copy_config "$REPO_DIR/zsh/zshrc" "$HOME/.zshrc"

  local user zsh_path
  user="$(id -un)"
  zsh_path="$(command -v zsh)"
  [ "$(getent passwd "$user" | cut -d: -f7)" != "$zsh_path" ] || return 0
  log "把 $user 的登录 Shell 改为 $zsh_path"
  as_root usermod -s "$zsh_path" "$user" || warn "修改登录 Shell 失败,请手动执行:chsh -s $zsh_path"
}

sshd_effective() {
  as_root /usr/sbin/sshd -T 2>/dev/null
}

ssh_is_hardened() {
  local effective
  effective="$(sshd_effective)" || return 1
  grep -qx 'passwordauthentication no' <<<"$effective" &&
    grep -qx 'kbdinteractiveauthentication no' <<<"$effective" &&
    grep -qx 'pubkeyauthentication yes' <<<"$effective"
}

harden_ssh() {
  [ "$SHOULD_HARDEN_SSH" -eq 1 ] || return 0
  # 普通用户能用 sudo,所以可以彻底禁止 root 登录;直接用 root 的机器只能保留密钥登录。
  local root_login="no"
  if [ "$(id -u)" -eq 0 ]; then root_login="prohibit-password"; fi

  log "SSH 改为只允许密钥登录(PermitRootLogin $root_login)"
  chmod go-w "$HOME" "$HOME/.ssh" "$HOME/.ssh/authorized_keys" # 权限过宽时 sshd 会忽略公钥
  as_root install -d -m 0755 /run/sshd "$(dirname "$SSHD_DROPIN")" # 按需启动的 sshd 可能还没建 /run/sshd

  local previous=""
  if [ -f "$SSHD_DROPIN" ]; then previous="$(as_root cat "$SSHD_DROPIN")"; fi
  printf '%s\n' \
    '# 由 init-server.sh 生成' \
    'PubkeyAuthentication yes' \
    'PasswordAuthentication no' \
    'KbdInteractiveAuthentication no' \
    "PermitRootLogin $root_login" |
    as_root tee "$SSHD_DROPIN" >/dev/null

  # 以 sshd 实际解析的结果为准;不对就还原,且不重载正在运行的服务。
  if ! ssh_is_hardened; then
    if [ -n "$previous" ]; then
      printf '%s\n' "$previous" | as_root tee "$SSHD_DROPIN" >/dev/null
    else
      as_root rm -f "$SSHD_DROPIN"
    fi
    die "SSH 配置没有生效,已还原。请检查 /etc/ssh/sshd_config 是否包含 sshd_config.d。"
  fi

  if [ -d /run/systemd/system ]; then
    as_root systemctl try-reload-or-restart ssh || die "重载 SSH 服务失败,请执行:systemctl status ssh"
  else
    warn "没有检测到 systemd,请自行重载 SSH 服务。"
  fi
}

print_summary() {
  echo
  log "完成"
  if [ "${#BACKUPS[@]}" -gt 0 ]; then
    echo "原有配置已备份为:"
    printf '  %s\n' "${BACKUPS[@]}"
  fi
  echo "接下来:"
  if [ "$IS_MINIMAL" -eq 0 ]; then
    echo "  - 重新登录,或执行 exec zsh -l,进入新的 Shell。"
    echo "  - 这台机器独有的配置写到 ~/.zshrc.local。"
  fi
  echo "  - 执行 tmux new -A -s main,断线后用同一条命令恢复现场(前缀键 Ctrl-a)。"
  if [ "$SHOULD_HARDEN_SSH" -eq 1 ]; then
    echo "  - 先别关当前窗口!另开一个窗口确认能用密钥登录。"
    echo "    如果登不上,在当前窗口删除 $SSHD_DROPIN 并重载 ssh 服务。"
  fi
}

main() {
  parse_args "$@"
  check_platform
  check_privileges
  check_ssh_prerequisites
  trap 'on_error "$LINENO" "$BASH_COMMAND"' ERR

  install_packages
  enable_auto_upgrades
  sync_repo
  install_ghostty_terminfo
  copy_config "$REPO_DIR/tmux/tmux.conf" "$HOME/.tmux.conf"
  setup_zsh
  harden_ssh
  print_summary
}

main "$@"
