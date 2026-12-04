# CFPilot 容器镜像 · 多架构
#
# ⚠️ 关于 ARG TARGETARCH 的坑（上游镜像 arm64 装成 amd64 的真正原因）：
#
#   上游写法：
#       ARG TARGETARCH=amd64
#       COPY dist/${TARGETARCH}/cfpilot /usr/local/bin/cfpilot
#
#   在 buildx 多平台构建里，`COPY` 的源路径是在**构建上下文**里解析的，
#   而 `${TARGETARCH}` 是**目标平台**的架构变量。
#   问题：COPY 阶段没有做 QEMU 模拟，它是在**宿主机架构**下执行文件选择逻辑的，
#   buildx 传给 COPY 层的路径解析按构建平台走，导致：
#       #16 [linux/arm64->amd64 3/6] COPY dist/amd64/cfpilot /usr/local/bin/cfpilot
#   —— arm64 变体里被塞进了 **amd64** 的二进制。
#   结果：aarch64 上运行直接 `exec format error`。
#
#   正确做法：不要让 Dockerfile 自己猜哪个文件是哪个架构，
#   而是**在 CI 里按平台分别构建**，把二进制放在固定路径 `dist/cfpilot`，
#   Dockerfile 只做一次无条件的 COPY。
#
#   本仓库的 .github/workflows/build-docker.yml 采用该方式：
#     - 编译阶段分别产出 dist/amd64/cfpilot 与 dist/arm64/cfpilot（各自静态、架构已校验）
#     - 构建阶段对每个平台单独跑一次 buildx（--platform linux/arm64 等），
#       并把对应二进制 COPY 进构建上下文根目录的固定名
#     - Dockerfile 无条件 `COPY cfpilot /usr/local/bin/cfpilot`

ARG ALPINE_VERSION=3.21
FROM alpine:${ALPINE_VERSION}

# ca-certificates —— 访问 Cloudflare API 的 HTTPS 必需（Alpine 默认不带）
# tzdata         —— 定时任务的「运行时刻」按本地时区解析；缺了会退化成 UTC
# gcompat        —— glibc 兼容层（见下方「容器内自更新」说明）
RUN apk add --no-cache ca-certificates tzdata gcompat && \
    addgroup -g 10001 -S cfpilot && \
    adduser -u 10001 -S -G cfpilot -h /app cfpilot

# 构建上下文里的 cfpilot 由 CI 按目标平台放入（见 workflow 的 build-matrix job）
COPY cfpilot /usr/local/bin/cfpilot
# ⚠️ 属主必须是 cfpilot，且**目录 /usr/local/bin 必须对 cfpilot 可写**。
#
#   应用内「重启并更新应用」用的是 rename-swap 自我替换
#   （packages/desktop/internal/update/apply.go）：
#       1. rename(/usr/local/bin/cfpilot, /usr/local/bin/cfpilot.old)
#       2. rename(新下载的文件, /usr/local/bin/cfpilot)
#   rename 需要对**所在目录**有写权限，而不只是对文件本身有权限。
#   若目录是 root:root 755（上游默认），非 root 的 cfpilot 用户会得到
#   "rename ...: permission denied" —— 上游容器里这个按钮是必然失败的。
#   这里把 /usr/local/bin 整个目录交给 cfpilot，让自更新能真正跑通。
RUN chmod 0755 /usr/local/bin/cfpilot && \
    chown -R cfpilot:cfpilot /usr/local/bin

# ─────────────────────────────────────────────────────────────
# 容器内自更新（为什么需要 gcompat）
#
# 「重启并更新应用」下载的是 GitHub Release 里的**桌面版**产物
#   cfpilot-<ver>-linux-arm64
# 它由 scripts/build-desktop.mjs 带 `-tags=cfp_gui` 编译
# （见该文件第 295-296 行），cfp_gui 会启用 purego 的 cgo_import_dynamic，
# 因此链接的是 **glibc**，PT_INTERP = /lib/ld-linux-aarch64.so.1。
#
# 而本镜像是 Alpine（musl），根本没有 /lib/ld-linux-aarch64.so.1。
# 结果：即使把目录权限修好，替换进去的新程序也会因找不到解释器而无法启动，
#       容器直接崩溃 —— 比「更新失败」更糟。
#
# gcompat 提供 /lib/ld-linux-aarch64.so.1（一个 musl 之上的 glibc 兼容层），
# 实测 0.72.1 的桌面版产物在 Alpine + gcompat 下能正常启动并提供面板服务。
# 它只影响自更新换进来的新二进制；镜像自带的静态产物本来就不需要它。
#
# ⚠️ 还有一个**执行位**问题（上游的缺陷，Linux 桌面版同样中招）：
#   update.Download 用 os.Create(targetPath) 落盘，权限是 0644（无执行位）。
#   apply.go 的 rename-swap 把这个文件**原样**搬到 /usr/local/bin/cfpilot，
#   搬完的新程序没有 +x → exec 时报 "Permission denied"。
#   上游全仓没有任何 chmod（Windows/macOS 不依赖执行位，所以没暴露）。
#
#   解决办法：用一个 wrapper 启动。wrapper 每次启动前把主程序补上 0755，
#   再 exec 它。这样无论主程序是被镜像装进去的、还是被自更新换进来的，
#   执行位都会被修正 —— 上游哪天修了 chmod，wrapper 也只是多一次 chmod，无害。
# ─────────────────────────────────────────────────────────────

# 启动包装器：确保主程序有执行位后再 exec。
# 用 exec 是为了不引入多余的父进程（PID 1 信号传递、优雅退出都依赖这点）。
COPY entrypoint.sh /usr/local/bin/cfpilot-entrypoint
RUN chmod 0755 /usr/local/bin/cfpilot-entrypoint && \
    chown root:root /usr/local/bin/cfpilot-entrypoint

# ─────────────────────────────────────────────────────────────
# 安全姿态
# ─────────────────────────────────────────────────────────────
# 面板持有 **Cloudflare Token 的读写权限**，能部署与删除 Cloudflare 项目、
# 读写 KV、查看全部优选池与订阅密钥。
# 因此进程以非 root 用户（uid 10001）运行，配置与凭据落在 /data（0700）。
# 真正的访问边界由宿主机上的端口映射决定（见 compose.yaml）。
ENV CFPILOT_DATA_DIR=/data
ENV HOME=/app
ENV CFPILOT_PORT=19726
# 容器里必须监听 0.0.0.0 —— Docker 端口转发连的是容器网卡地址，
# 只监听回环会「连得上但没响应」。这不等于对外开放。
ENV CFPILOT_LISTEN_ADDR=0.0.0.0

RUN mkdir -p /data && chown cfpilot:cfpilot /data
VOLUME ["/data"]

USER cfpilot
WORKDIR /app
EXPOSE 19726

HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
    CMD wget -q --spider "http://127.0.0.1:${CFPILOT_PORT}/" || exit 1

ENTRYPOINT ["/usr/local/bin/cfpilot-entrypoint", "--no-tray", "--no-browser", "--console"]
