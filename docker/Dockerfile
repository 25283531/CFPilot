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
RUN apk add --no-cache ca-certificates tzdata && \
    addgroup -g 10001 -S cfpilot && \
    adduser -u 10001 -S -G cfpilot -h /app cfpilot

# 构建上下文里的 cfpilot 由 CI 按目标平台放入（见 workflow 的 build-matrix job）
COPY cfpilot /usr/local/bin/cfpilot
RUN chmod 0755 /usr/local/bin/cfpilot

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

ENTRYPOINT ["/usr/local/bin/cfpilot", "--no-tray", "--no-browser", "--console"]
