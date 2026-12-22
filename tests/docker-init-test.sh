#!/usr/bin/env bash
# 在干净的容器里端到端跑 init-server.sh 并检查结果。
#
#   tests/docker-init-test.sh [镜像]                      # 默认 ubuntu:24.04,以 root 执行
#   TEST_USER=tester tests/docker-init-test.sh debian:13  # 以普通用户 + sudo 执行
#
# 分成 shell 和 ssh 两部分,各用一个容器并行跑。容器里没有 systemd,所以测不到 SSH 服务的重载。

set -euo pipefail

readonly SRC_MOUNT="/src"
readonly DROPIN="/etc/ssh/sshd_config.d/00-customization.conf"
FAILURES=0

run_container() {
  local image=${1:-ubuntu:24.04} repo_root
  repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
  echo "### $image user=${TEST_USER:-root}"
  local logs part status=0 pids=()
  logs="$(mktemp -d)"
  for part in shell ssh; do
    docker run --rm -e TEST_USER="${TEST_USER:-}" -v "$repo_root:$SRC_MOUNT:ro" \
      "$image" bash "$SRC_MOUNT/tests/docker-init-test.sh" --inside "$part" >"$logs/$part" 2>&1 &
    pids+=($!)
  done
  for part in "${pids[@]}"; do wait "$part" || status=1; done
  cat "$logs/shell" "$logs/ssh"
  rm -rf "$logs"
  return "$status"
}

check() {
  local description=$1
  shift
  if "$@" >/dev/null 2>&1; then
    echo "PASS  $description"
  else
    echo "FAIL  $description"
    FAILURES=$((FAILURES + 1))
  fi
}

root_do() { if [ "$(id -u)" -eq 0 ]; then "$@"; else sudo "$@"; fi; }
lacks() { ! "$@"; }
backup_count() { find "$HOME" -maxdepth 1 -name '*.bak.*' | wc -l | tr -d ' '; }
login_shell() { getent passwd "$(id -un)" | cut -d: -f7; }
sshd_has() { grep -qx "$1" <<<"$(root_do /usr/sbin/sshd -T)"; }

# 交互式启动 zsh:没有任何报错,插件、主机名提示符和 .zshrc.local 都生效。
zsh_starts_cleanly() {
  local output
  # script 提供伪终端,和真实登录一致
  cat >"$HOME/probe.zsh" <<'PROBE'

    (( $+functions[_zsh_autosuggest_start] && $+functions[_zsh_highlight] )) &&
    [[ "$PROMPT" == *%n@%m* && "$LOCAL_LOADED" == 1 && "$(locale charmap)" == UTF-8 ]] &&
    alias bat && echo READY
PROBE
  output="$(TERM=xterm-ghostty script -qec "zsh -ic 'source ~/probe.zsh'" /dev/null </dev/null | tr -d '\r')" || true
  [ "$output" = "bat=batcat
READY" ] || { echo "zsh 输出:$output" >&3; return 1; }
}

tmux_config_loads() {
  tmux -L t -f /dev/null new-session -d
  local status=0
  tmux -L t source-file "$HOME/.tmux.conf" || status=$?
  tmux -L t kill-server
  return "$status"
}

run_inside() {
  local part=$1
  exec 3>&1
  if [ -n "${TEST_USER:-}" ] && [ "$(id -u)" -eq 0 ]; then
    apt-get update -qq
    DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends sudo >/dev/null
    useradd -m -s /bin/bash "$TEST_USER"
    echo "$TEST_USER ALL=(ALL) NOPASSWD:ALL" >"/etc/sudoers.d/$TEST_USER"
    exec sudo -u "$TEST_USER" -H bash "$SRC_MOUNT/tests/docker-init-test.sh" --inside "$part"
  fi

  local repo="$HOME/customization_config"
  cp -R "$SRC_MOUNT" "$repo"
  # 远端指向不存在的路径,保证测的是工作区内容。
  sed -i 's#^\([[:space:]]*url = \).*#\1/nonexistent#' "$repo/.git/config"
  "test_$part" "$repo"

  if [ "$FAILURES" -gt 0 ]; then
    echo "### $part:$FAILURES 项检查失败"
    exit 1
  fi
  echo "### $part:全部通过"
}

test_shell() {
  local repo=$1
  echo "# 原有配置" >"$HOME/.zshrc"
  echo "LOCAL_LOADED=1" >"$HOME/.zshrc.local"

  echo "--- --minimal"
  bash "$repo/init-server.sh" --minimal
  check "minimal 不装 zsh" lacks command -v zsh
  check "minimal 不动 .zshrc" grep -q 原有配置 "$HOME/.zshrc"
  check "xterm-ghostty 可用" infocmp xterm-ghostty
  check "root 也能用 xterm-ghostty" root_do infocmp xterm-ghostty
  check "tmux 配置加载无报错" tmux_config_loads
  check "自动安全更新已开启" grep -q 'Unattended-Upgrade "1"' /etc/apt/apt.conf.d/20auto-upgrades

  echo "--- 完整安装"
  bash "$repo/init-server.sh"
  local tool
  for tool in zsh fzf rg batcat btop ncdu jq; do check "$tool 可执行" command -v "$tool"; done
  check "原有 .zshrc 已备份" grep -q 原有配置 "$HOME"/.zshrc.bak.*
  check "登录 Shell 是 zsh" test "$(login_shell)" = "$(command -v zsh)"
  check "zsh 启动无报错且配置生效" zsh_starts_cleanly

  echo "--- 重复执行"
  local backups
  backups="$(backup_count)"
  bash "$repo/init-server.sh"
  check "没有产生新备份" test "$(backup_count)" -eq "$backups"
  check "未知参数报错" lacks bash "$repo/init-server.sh" --bogus
}

test_ssh() {
  local repo=$1 expected_root_login="no"
  if [ "$(id -u)" -eq 0 ]; then expected_root_login="without-password"; fi
  echo "--- --harden-ssh"
  root_do apt-get update -qq
  root_do env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends openssh-server >/dev/null
  check "没有公钥时拒绝" lacks bash "$repo/init-server.sh" --minimal --harden-ssh
  install -d -m 0700 "$HOME/.ssh"
  ssh-keygen -q -t ed25519 -N '' -f "$HOME/key"
  echo "command=\"echo no\" $(cat "$HOME/key.pub")" >"$HOME/.ssh/authorized_keys"
  check "只有 command= 公钥时拒绝" lacks bash "$repo/init-server.sh" --minimal --harden-ssh
  check "拒绝时没有改 SSH 配置" test ! -e "$DROPIN"
  cat "$HOME/key.pub" >"$HOME/.ssh/authorized_keys"
  # 模拟云镜像自带的、允许密码登录的配置
  echo "PasswordAuthentication yes" | root_do tee /etc/ssh/sshd_config.d/50-cloud-init.conf >/dev/null
  bash "$repo/init-server.sh" --minimal --harden-ssh
  check "密码登录已禁用" sshd_has "passwordauthentication no"
  check "root 登录策略正确" sshd_has "permitrootlogin $expected_root_login"
  root_do /usr/sbin/sshd -p 2222
  local ssh_opts=(-p 2222 -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o BatchMode=yes)
  check "密钥可以登录" ssh "${ssh_opts[@]}" -i "$HOME/key" localhost true
  check "没有密钥无法登录" lacks ssh "${ssh_opts[@]}" localhost true

  root_do rm "$DROPIN"
  root_do sed -i 's/^Include/#Include/' /etc/ssh/sshd_config
  check "配置不生效时报错" lacks bash "$repo/init-server.sh" --minimal --harden-ssh
  check "配置不生效时已还原" test ! -e "$DROPIN"
}

if [ "${1:-}" = "--inside" ]; then run_inside "$2"; else run_container "$@"; fi
