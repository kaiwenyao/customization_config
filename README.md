# customization_config

个人开发环境配置:Ghostty、tmux、Zsh、Neovim、Vim、VS Code、pi。

| 路径 | 内容 | 应用到本地的位置 |
|---|---|---|
| `ghostty/config.ghostty` | Ghostty 终端配置(macOS) | `~/.config/ghostty/config.ghostty` |
| `tmux/tmux.conf` | tmux 配置 | `~/.tmux.conf` |
| `nvim-for-macmini/` | Neovim 配置(基于 LazyVim) | `~/.config/nvim` |
| `config_of_vim` | 旧的 Vim 配置 | `~/.vimrc` |
| `vscode/` | VS Code 的跨平台配置(主题、字体、高亮、格式化、代码片段) | VS Code 用户配置目录,见 [VS Code](#vs-code) |
| `pi/packages.txt` | pi coding agent 的插件清单 | 用 `pi install` 安装,见 [pi](#pi) |
| `zsh/zshrc` | 远程 Linux 机器的 Zsh 配置 | `~/.zshrc` |
| `ghostty/xterm-ghostty.terminfo` | 让远程 Linux 认识 Ghostty 终端 | 系统 terminfo 目录 |
| `init-server.sh` | Debian / Ubuntu 远程机器初始化脚本 | — |
| `install.sh` | Debian / Ubuntu 开发环境(Neovim)安装脚本 | — |

## 远程机器初始化(Debian / Ubuntu)

拿到一台新机器后,在远程机器上执行(root 或带 sudo 的普通用户均可,不要在前面加 `sudo`):

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/kaiwenyao/customization_config/master/init-server.sh)
```

提示没有 `curl` 时,先用 root 或 sudo 执行 `apt-get update && apt-get install -y curl ca-certificates`。

### 功能

- **Zsh**:安装 Oh My Zsh、自动建议和语法高亮,设为登录 Shell;提示符带 `用户@主机名`,避免把远程当成本地
- **tmux**:安装并应用本仓库的配置,断线后可以恢复现场
- **Ghostty 兼容**:安装 `xterm-ghostty` 的 terminfo,避免退格错乱、`clear` 报错
- **小工具**:fzf、ripgrep、bat、btop、ncdu、jq
- **自动安全更新**:开启 unattended-upgrades,不会自动重启机器

已有的配置会改名为 `<原路径>.bak.<时间戳>`,不会被删除。脚本可以重复执行,仓库更新后重新执行即可同步。

### 参数

参数加在命令末尾,可以组合使用,比如初始化一台 K8s 节点并禁用密码登录:

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/kaiwenyao/customization_config/master/init-server.sh) --minimal --harden-ssh
```

| 参数 | 作用 |
|---|---|
| `--minimal` | 只装 tmux、Ghostty 兼容和自动安全更新,适合 K8s 节点 |
| `--harden-ssh` | 禁用 SSH 密码登录。普通用户执行时还会禁止 root 登录,root 执行时 root 只能用密钥登录。没有配置公钥时会拒绝执行 |

### 使用后

重新登录即可进入 Zsh。执行 `tmux new -A -s main` 进入 tmux,断线重连后用同一条命令恢复。

使用 `--harden-ssh` 后,先别关当前窗口,另开一个窗口确认能登录。脚本不配置防火墙,因为需要放行的端口取决于机器用途。

某台机器独有的配置写到 `~/.zshrc.local`。需要 Neovim 开发环境时,再执行下面的 `install.sh`。

改动脚本后在容器里验证:`tests/docker-init-test.sh ubuntu:24.04`

## Linux 一键安装(Debian / Ubuntu)

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/kaiwenyao/customization_config/master/install.sh)
```

root 或带 sudo 的普通用户都可以执行(普通用户请直接执行,不要在前面加 `sudo`,脚本会在需要时自己调用),支持 x86_64 和 arm64。脚本会:

- 用 apt 安装 tmux、git、ripgrep、fd、编译器、python3-venv 等依赖
- 把 Neovim 官方最新版装到 `/opt/nvim`(apt 里的版本低于 LazyVim 的要求),Node.js 官方二进制装到 `/opt/node`,lazygit 和 tree-sitter CLI 装到 `/usr/local/bin`
- 把仓库克隆到 `~/customization_config`,并把配置复制到 `~/.tmux.conf` 和 `~/.config/nvim`(之前用软链接装过的会直接换成副本)
- 按 `lazy-lock.json` 无头安装 Neovim 插件

官方预编译的 tree-sitter CLI 要求 glibc 2.39(Ubuntu 24.04、Debian 13 及以上)。在更旧的系统上(Ubuntu 22.04、Debian 12),脚本会用临时的 Rust 工具链从源码编译它,多花几分钟,编译完工具链即删除。

已有的配置不会被删除,而是改名为 `<原路径>.bak.<时间戳>`。脚本可以重复执行,已经装好的部分会跳过。

装完后执行 `nvim`,首次启动还会继续安装 LSP(Mason)和语法解析器,等它装完后重启一次。图标需要在**本地终端**里启用一个 [Nerd Font](https://www.nerdfonts.com/)。

可选参数加在命令末尾:

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/kaiwenyao/customization_config/master/install.sh) --with-java
```

| 参数 | 作用 |
|---|---|
| `--with-java` | 额外安装 JDK 21(Java LSP 需要,体积较大所以默认不装) |
| `--no-sync` | 跳过无头安装插件,留到首次打开 `nvim` 时再装 |

环境变量 `CUSTOMIZATION_CONFIG_DIR` 可以改变仓库的克隆位置。

改动脚本后,可以在容器里端到端验证(需要 Docker):

```bash
tests/docker-test.sh ubuntu:24.04
```

下面是 macOS 上的手动步骤。

## 拉取仓库

```bash
git clone https://github.com/kaiwenyao/customization_config.git ~/customization_config
cd ~/customization_config
```

下面的命令都假设当前目录是仓库根目录。配置都是**复制**到本地的,不用软链接:本地文件和仓库里的只保持内容一致,两边的改动都要手动复制过去,见最后的[同步更新](#同步更新)。

## Ghostty

### 安装

```bash
brew install --cask ghostty
```

### 应用配置

```bash
mkdir -p ~/.config/ghostty
[ -e ~/.config/ghostty/config.ghostty ] && mv ~/.config/ghostty/config.ghostty ~/.config/ghostty/config.ghostty.bak
cp ghostty/config.ghostty ~/.config/ghostty/config.ghostty
```

在 Ghostty 里按 `⌘⇧,` 重载配置。

### 配置内容

- 主题:Catppuccin Latte(浅色,和 Neovim 保持一致),字号 16,行高加 10%
- 窗口:内边距 12×10,标签页式标题栏,重启后恢复窗口,关闭时不确认
- 光标:闪烁的方块,关掉 shell 集成对光标形状的修改
- Option 键当作 Alt,选中即复制,打字时隐藏鼠标
- 全局快捷键 ``Ctrl+` `` 在任意应用中呼出下拉终端(需要在系统设置里给 Ghostty 辅助功能权限)

### 快捷键

| 按键 | 作用 |
|---|---|
| `⌘D` | 向右分屏 |
| `⌘⇧D` | 向下分屏 |
| `⌘⌥←` `→` `↑` `↓` | 切换分屏 |
| ``Ctrl+` `` | 全局下拉终端 |

## tmux

### 安装

```bash
brew install tmux
```

### 应用配置

```bash
[ -e ~/.tmux.conf ] && mv ~/.tmux.conf ~/.tmux.conf.bak
cp tmux/tmux.conf ~/.tmux.conf
```

新开的 tmux 会自动加载。如果 tmux 已经在运行,执行一次:

```bash
tmux source-file ~/.tmux.conf
```

### 配置内容

- 前缀键改为 `Ctrl-a`(连按两次把 `Ctrl-a` 发给 shell)
- 开启鼠标:滚动、点选窗格、拖拽调整大小
- 回滚历史 50000 行
- `escape-time` 降到 10ms,避免 Neovim 里按 `Esc` 卡顿
- 窗口和窗格从 1 开始编号,关闭窗口后自动重新编号
- 真彩色(`tmux-256color` + RGB)
- 分屏和新窗口沿用当前目录
- 复制模式使用 vi 键位,复制内容进入系统剪贴板(macOS 和 Linux 通用)

### 常用键位

都先按前缀键 `Ctrl-a`:

| 按键 | 作用 |
|---|---|
| `\|` | 左右分屏 |
| `-` | 上下分屏 |
| `h` `j` `k` `l` | 切换到左 / 下 / 上 / 右窗格 |
| `c` | 新窗口 |
| `[` | 进入复制模式,`v` 开始选择,`y` 复制 |
| `r` | 重载配置 |

开启鼠标后,终端自带的拖选会被 tmux 接管,拖选结束即复制到系统剪贴板。

复制到剪贴板有两条路,配置会自动选择:

- 本机有剪贴板工具时直接调用:macOS 用 `pbcopy`,Linux 桌面用 `wl-copy`(Wayland)或 `xclip`(X11)
- 同时开启 OSC 52(`set-clipboard on`):通过 SSH 连到没有桌面的服务器时,复制内容会经终端传回本地剪贴板。这需要终端支持 OSC 52,比如 iTerm2、kitty、WezTerm、Ghostty、Windows Terminal

## Neovim

配置基于 [LazyVim](https://www.lazyvim.org/),目录名是 `nvim-for-macmini`。

### 依赖

```bash
brew install neovim git ripgrep fd lazygit
```

另外需要:

- 一个 [Nerd Font](https://www.nerdfonts.com/) 并在终端里启用,否则图标显示为乱码
- C 编译器(macOS 上执行 `xcode-select --install`),nvim-treesitter 编译语法解析器时要用
- Node.js、JDK、Python:对应语言的 LSP 需要,只装自己用得到的即可

### 应用配置

```bash
[ -e ~/.config/nvim ] && mv ~/.config/nvim ~/.config/nvim.bak
mkdir -p ~/.config
cp -R nvim-for-macmini ~/.config/nvim
```

如果之前用过别的 Neovim 配置,建议同时清掉旧的插件和缓存,避免冲突:

```bash
mv ~/.local/share/nvim ~/.local/share/nvim.bak
mv ~/.local/state/nvim ~/.local/state/nvim.bak
mv ~/.cache/nvim ~/.cache/nvim.bak
```

然后启动 `nvim`。首次启动会自动安装 lazy.nvim 和所有插件,等它装完后重启一次。

要让插件版本和仓库里的 `lazy-lock.json` 完全一致,在 Neovim 里执行:

```vim
:Lazy restore
```

装完后可以用 `:checkhealth` 检查缺少的依赖。

### 配置内容

- 配色:Catppuccin Latte(浅色,和 VS Code 主题保持一致),见 `lua/plugins/colorscheme.lua`
- 启用的 LazyVim extras(见 `lazyvim.json`):
  - 语言:Java、Python、TypeScript、Docker、JSON、Markdown
  - 编辑器:mini-files 文件浏览
  - 工具:project 项目切换
- Java 用 `google-java-format` 格式化,见 `lua/plugins/conform.lua`。如果没有自动装上,在 Neovim 里执行 `:MasonInstall google-java-format`
- `lua/config/` 下的 `options.lua`、`keymaps.lua`、`autocmds.lua` 目前是空的,用的都是 LazyVim 默认值

### 更新插件

在 Neovim 里执行 `:Lazy sync`,它会更新本地的 `~/.config/nvim/lazy-lock.json`。复制回仓库再提交:

```bash
cp ~/.config/nvim/lazy-lock.json nvim-for-macmini/lazy-lock.json
git add nvim-for-macmini/lazy-lock.json
git commit -m "chore: update lazy-lock"
git push
```

## Vim

`config_of_vim` 是一份旧的 `.vimrc`,不依赖任何插件:

```bash
[ -e ~/.vimrc ] && mv ~/.vimrc ~/.vimrc.bak
cp config_of_vim ~/.vimrc
```

## VS Code

只收录 macOS、Linux、Windows 通用的配置,不是完整的 `settings.json` 备份。

| 系统 | 用户配置目录 |
|---|---|
| macOS | `~/Library/Application Support/Code/User` |
| Linux | `~/.config/Code/User` |
| Windows | `%APPDATA%\Code\User` |

### 应用配置

先安装 [JetBrains Mono](https://www.jetbrains.com/lp/mono/) 字体(没装时会依次回退到 Consolas、Courier New),再安装主题和格式化扩展:

```bash
while read -r ext; do code --install-extension "$ext" </dev/null; done < vscode/extensions.txt
```

新机器上直接复制(macOS 示例,其他系统换掉目录):

```bash
CODE_USER="$HOME/Library/Application Support/Code/User"
mkdir -p "$CODE_USER/snippets"
[ -e "$CODE_USER/settings.json" ] && mv "$CODE_USER/settings.json" "$CODE_USER/settings.json.bak"
cp vscode/settings.json "$CODE_USER/settings.json"
cp vscode/snippets/*.json "$CODE_USER/snippets/"
```

已经有自己配置的机器,把 `vscode/settings.json` 里需要的项手动合并进去,不要整份覆盖。同名的代码片段文件会被覆盖。

### 配置内容

- 主题和图标:Catppuccin Latte,和 Ghostty、Neovim 保持一致
- 字体:JetBrains Mono,字号 16(编辑器、终端、Markdown 预览等),关闭连字
- 高亮:注释改为绿色 `#61AC5A`,显示边界空白字符
- 各语言的缩进和默认格式化工具
- 代码片段:HTML(`htmlbase`)、Java(`souf`)、Vue(`vue1`)

本机路径、Cookie 和令牌不要提交,这个仓库是公开的。改了本地配置后,只把通用的项手动挑进 `vscode/settings.json`,不要整份复制。

## pi

`pi/packages.txt` 是 pi coding agent 的用户级插件清单,每行一个来源,不锁定版本。

### 安装插件

先装好 pi,再执行:

```bash
while read -r pkg; do pi install "$pkg" </dev/null; done < pi/packages.txt
```

### 插件列表

| 插件 | 作用 |
|---|---|
| `@agegr/pi-ask-user` | 让模型用选择题向你提问 |
| `@agegr/pi-tic-tac-toe` | 和 agent 下井字棋 |
| `@agegr/pi-buddy` | Pi Web 里跟随 agent 活动的小伙伴 |
| `pi-context-view` | 查看上下文占用,以及系统提示词、工具定义等隐藏内容 |
| `@quintinshaw/pi-dynamic-workflows` | 动态工作流,把任务分发给大量子 agent |
| `pi-web-access` | 网页搜索、抓取 URL、PDF 提取、视频理解 |
| `pi-subagents` | 子 agent 委派和多 agent 工作流 |
| `pi-goal-x` | `/goal` 目标规划和进度跟踪 |
| `ayghri/i-have-adhd` | 让输出更适合 ADHD 读者:先说下一步、步骤编号、少跑题 |
| `@plannotator/pi-extension` | 交互式批注计划、消息和代码审查 |
| `@dietrichgebert/ponytail` | “懒惰的资深工程师”模式,尽量少写代码 |

### 更新清单

本地增删插件后,重新导出(需要 `jq`):

```bash
jq -r '.packages[] | if type == "string" then . else .source end' ~/.pi/agent/settings.json > pi/packages.txt
```

只导出插件清单,不要提交 `~/.pi/agent` 下的 `auth.json`、`models.json`、`web-push.json` 和会话记录,里面可能有密钥和隐私内容。

## 同步更新

配置是复制过去的,本地和仓库不会自动同步。

仓库更新后,拉下来再复制到本地:

```bash
cd ~/customization_config
git pull
cp ghostty/config.ghostty ~/.config/ghostty/config.ghostty
cp tmux/tmux.conf ~/.tmux.conf
rsync -a --delete nvim-for-macmini/ ~/.config/nvim/
```

然后 Ghostty 按 `⌘⇧,` 重载,tmux 按 `Ctrl-a` 再按 `r` 重载,Neovim 重启即可。Linux 上直接重新执行一键安装脚本,它会备份和仓库不一致的本地配置再复制。

改了本地配置后,复制回仓库再提交:

```bash
cd ~/customization_config
cp ~/.config/ghostty/config.ghostty ghostty/config.ghostty
cp ~/.tmux.conf tmux/tmux.conf
rsync -a --delete ~/.config/nvim/ nvim-for-macmini/
git status
```

`rsync --delete` 会让目标目录和源目录完全一致(包括删掉多出来的文件),方向别写反。
