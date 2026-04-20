# claude-coexist

![claude-coexist](image.png)

在 macOS 与 Linux/WSL 上并行管理多个 Claude Code 账户的小工具。

[English →](README.md)

---

## 这是什么

`claude-coexist` 是一个很小的 shell 工具，帮你在同一台机器上并行管理多个 Claude Code 账户（例如个人账户 + 工作账户），无需反复登出登入。

它利用 Claude Code 官方支持的 `CLAUDE_CONFIG_DIR` 环境变量：为每个账户分配独立的配置目录，然后为每个账户生成一个 shell 别名。所以它不是 hack，只是把官方机制包装成一键可用。

## 为什么需要它

默认情况下，Claude Code 的登录凭据存放在 `~/.claude/`。同一时间只能有一个账户登录，想切换就得反复登出登入，非常烦。

用这个工具之后：每个账户有自己独立的目录，通过别名一键进入：

```
claude-work       # 进入工作账户
claude-personal   # 进入个人账户
```

## 安装

两种方式，任选其一。

### 方式 1：curl 一行安装

```bash
curl -fsSL https://raw.githubusercontent.com/inosven/Claude-Coexist/main/install-remote.sh | bash
```

安装完脚本到 `~/.local/bin/claude-coexist`。如果 `~/.local/bin` 不在你的 `PATH` 里，脚本会提示你怎么加。

你也可以在安装的同时立刻新增一个账户：

```bash
curl -fsSL https://raw.githubusercontent.com/inosven/Claude-Coexist/main/install-remote.sh | bash -s -- add work
```

### 方式 2：git clone

```bash
git clone https://github.com/inosven/Claude-Coexist.git
cd Claude-Coexist
chmod +x claude-coexist.sh
```

## 使用

### 添加账户

```bash
./claude-coexist.sh add work
./claude-coexist.sh add personal
source ~/.zshrc   # 或 source ~/.bashrc
```

输出示例：

```
✓ Added alias 'claude-work' to ~/.zshrc
✓ Config directory: ~/.claude-work

Next steps:
  1. Reload your shell:      source ~/.zshrc
  2. Launch this account:    claude-work
  3. Log in when prompted (browser will open)
```

### 列出账户

```bash
./claude-coexist.sh list
```

输出示例：

```
claude-work       ->   ~/.claude-work       (exists)
claude-personal   ->   ~/.claude-personal   (exists)
```

### 切换账户

加载完 shell rc 之后，直接用别名启动即可：

```bash
claude-work        # 启动工作账户
claude-personal    # 启动个人账户
```

每个别名会用对应的 `CLAUDE_CONFIG_DIR` 环境变量启动 `claude`，相互完全隔离。

### 移除单个账户

```bash
./claude-coexist.sh remove personal
```

只会删除 rc 文件里对应的别名，**不会**删除账户的配置目录 `~/.claude-personal`，数据安全。

### 完全卸载

```bash
./claude-coexist.sh uninstall
```

删除 rc 文件里整块由本工具管理的内容。所有 `~/.claude-*` 配置目录依然保留。

## 工作原理

- 为每个账户创建目录 `~/.claude-<n>`。
- 在 `~/.zshrc` 或 `~/.bashrc` 里追加一个带明确标记的管理块（`# >>> claude-coexist managed block >>> DO NOT EDIT` … `# <<< claude-coexist managed block <<<`）。
- 每个别名长这样：

  ```
  alias claude-<n>='CLAUDE_CONFIG_DIR=$HOME/.claude-<n> claude'
  ```

- 运行 `claude-<n>` 时，Claude Code 会把所有凭据、设置、会话历史都写入那个独立目录。账户之间互不干扰。

## 常见问题（FAQ）

**两个账户的对话历史能共享吗？**

默认不共享。如果确实需要共享，可以手动把某个账户的 `~/.claude-<n>/projects` 目录 symlink 到 `~/.claude/projects`。但请注意 credentials（凭据）不能共享，否则就失去隔离的意义了。

**MCP 配置呢？**

每个账户的 MCP 配置是独立的。如果两个账户想用相同的 MCP，要么在每个账户里各自配置一遍，要么手动复制 `.mcp.json` 文件。

**Windows 原生支持吗？**

不支持。由于 Claude Code 在 Windows 下的 `~/.claude.json` 有全局状态冲突，简单的别名方案不可靠。请用 WSL。Git Bash、MSYS、Cygwin 也会被拒绝，请改用 WSL。

**这个工具会修改我的什么文件？**

只有两处：

1. 在 `~/.zshrc`（或 `~/.bashrc`，根据你的 `$SHELL`）里追加一个用明确标记包围的块。
2. 创建 `~/.claude-<n>` 目录。

除此之外不碰任何文件。卸载时会移除这个管理块，但不会删除 `~/.claude-<n>` 目录，避免误删数据。

## 致谢

基于社区长期以来的实践思路，核心机制是 Claude Code 官方支持的 `CLAUDE_CONFIG_DIR` 环境变量（参考 [官方环境变量文档](https://code.claude.com/docs/en/env-vars)）。
