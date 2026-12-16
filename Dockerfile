# The official image with only the binary replaced, compiled from the patched
# source (the build context) with upstream's own build targets.
ARG UPSTREAM_TAG
FROM node:22-bookworm-slim AS node

FROM golang:1.25-bookworm AS build
COPY --from=node /usr/local/bin/node /usr/local/bin/node
COPY --from=node /usr/local/lib/node_modules /usr/local/lib/node_modules
RUN ln -s ../lib/node_modules/corepack/dist/corepack.js /usr/local/bin/corepack && corepack enable
ENV CI=1 COREPACK_ENABLE_DOWNLOAD_PROMPT=0 NX_DAEMON=false NX_NO_CLOUD=true NG_CLI_ANALYTICS=false GOTOOLCHAIN=auto
WORKDIR /src
COPY . .
RUN pnpm install --frozen-lockfile
# The packages the patches touch, after the generated code they need.
RUN pnpm nx run @zitadel/api:generate && go test ./internal/command/ ./internal/api/ui/login/... ./internal/i18n/...
# The version stays upstream's: setup steps and caches are keyed by it, so
# moving between this image and the official one changes nothing in the database.
ARG UPSTREAM_TAG
RUN ZITADEL_VERSION=$UPSTREAM_TAG pnpm nx run @zitadel/api:pack-linux-$(go env GOARCH) \
  && cp .artifacts/bin/linux/$(go env GOARCH)/zitadel /zitadel

FROM ghcr.io/zitadel/zitadel:${UPSTREAM_TAG}
COPY --from=build --chmod=755 /zitadel /app/zitadel
