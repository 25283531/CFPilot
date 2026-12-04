#!/bin/sh
# CFPilot 容器启动包装器
#
# ## 为什么需要它
#
# 应用内「重启并更新应用」的完整流程（上游 packages/desktop/internal/update/apply.go）：
#   1. rename(/usr/local/bin/cfpilot → cfpilot.old)   腾出路径
#   2. rename(新下载的文件 → /usr/local/bin/cfpilot)  换入新版
#   3. spawn helper（新版 exe 自己）→ 等旧进程退出 → 删 .old → 重启主程序
#
# 容器里有两个坑：
#
#   坑 A：目录权限
#     rename 需要对**所在目录**有写权限，而不只是对文件本身。
#     上游镜像里 /usr/local/bin 是 root:root 755，进程以非 root(uid 10001) 运行
#     → "rename ...: permission denied"。本镜像已把该目录 chown 给 cfpilot。
#
#   坑 B：执行位
#     下载端用 os.Create() 落盘，权限是 0644（**无执行位**），
#     rename 又原样保留源文件权限 → 换入的新程序不可执行，
#     第 3 步的 exec.Command(self) 会 EACCES。
#     上游在 apply.go 里补了 chmod 0755；这里再补一次作为兜底，
#     保证「镜像自带的」与「自更新换进来的」两种来源都可执行。
#
# ## 为什么这里用 exec 而不是循环重启
#
# 主程序在更新流程末尾会 os.Exit(0)（PID 1 退出 → 容器随之停止）。
# 这在容器里其实是**期望行为**：Docker 的 restart: unless-stopped
# 会用同一份容器文件系统重新拉起进程，此时 /usr/local/bin/cfpilot
# 已经是新版本 —— 更新自然生效。
#
# 所以本 wrapper 只负责「确保可执行」并 exec 出去，
# 不做 supervisor 循环（那会与上游的 helper 机制重复，且掩盖真实状态）。
#
# 用 exec 是为了不引入多余的父进程：PID 1 的信号传递（docker stop）
# 与优雅退出都依赖这一点。

set -e

BIN=/usr/local/bin/cfpilot

if [ ! -f "$BIN" ]; then
  echo "cfpilot: 主程序不存在：$BIN" >&2
  exit 1
fi

# 补执行位（已是可执行时这一步是空操作）
if [ ! -x "$BIN" ]; then
  chmod 0755 "$BIN" 2>/dev/null || true
fi

exec "$BIN" "$@"
