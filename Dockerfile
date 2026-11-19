# syntax=docker/dockerfile:1
# ---- 构建阶段：uv 安装依赖到独立虚拟环境 ----
FROM python:3.11-slim AS builder

COPY --from=ghcr.io/astral-sh/uv:latest /uv /usr/local/bin/uv

WORKDIR /app
ENV UV_COMPILE_BYTECODE=1 UV_LINK_MODE=copy

# 先装依赖（利用层缓存），再拷源码
COPY pyproject.toml uv.lock ./
COPY packages ./packages
# uv 的锁定 editable 路径从 /app 解析到这里；只复制公共包，不带运行库或凭据。
COPY --from=commerce_src ["/pyproject.toml", "/公共工程/commerce-service/pyproject.toml"]
COPY --from=commerce_src ["/src/commerce", "/公共工程/commerce-service/src/commerce"]
COPY --from=commerce_src ["/commerce_service", "/公共工程/commerce-service/commerce_service"]
COPY --from=knowledge_src ["/pyproject.toml", "/公共工程/knowledge-service/pyproject.toml"]
COPY --from=knowledge_src ["/src/knowledge", "/公共工程/knowledge-service/src/knowledge"]
RUN uv sync --frozen --no-install-project --no-dev

COPY app ./app

# ---- 运行阶段：slim 运行时，仅带 venv 与源码 ----
FROM python:3.11-slim

WORKDIR /app
ENV PATH="/app/.venv/bin:$PATH" PYTHONUNBUFFERED=1

COPY --from=builder /app/.venv /app/.venv
# editable 安装在运行阶段仍指向相同绝对路径。
COPY --from=commerce_src ["/pyproject.toml", "/公共工程/commerce-service/pyproject.toml"]
COPY --from=commerce_src ["/src/commerce", "/公共工程/commerce-service/src/commerce"]
COPY --from=commerce_src ["/commerce_service", "/公共工程/commerce-service/commerce_service"]
COPY --from=knowledge_src ["/pyproject.toml", "/公共工程/knowledge-service/pyproject.toml"]
COPY --from=knowledge_src ["/src/knowledge", "/公共工程/knowledge-service/src/knowledge"]
COPY packages ./packages
COPY app ./app
# 模型目录模板在启动时读取，必须随运行镜像提供。
COPY configs ./configs
# 合成品类资料只在显式 CATEGORY_KNOWLEDGE_MODE=fixture 时加载。
COPY knowledge ./knowledge
# 版本化商品底座放在只读目录，不能放进会被命名卷遮蔽的 /app/data。
COPY data/catalog-v3.jsonl ./catalog/catalog-v3.jsonl

# 运行时数据目录（会话/偏好；向量库走 QDRANT_URL 指向 qdrant 服务）
RUN mkdir -p /app/data
ENV DATA_DIR=/app/data

EXPOSE 8000
CMD ["uvicorn", "app.presentation.server:app", "--host", "0.0.0.0", "--port", "8000"]
