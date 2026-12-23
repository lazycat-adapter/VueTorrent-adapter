FROM node:22-alpine@sha256:b6f26b36c8ff49624cfdac716b8ea1138d606df02586a77d364bb5536a634f85 AS vuetorrent-builder
WORKDIR /src
COPY package.json package-lock.json* ./
RUN if [ -f package-lock.json ]; then npm ci --no-audit --no-fund; else npm install --no-audit --no-fund; fi
COPY . .
RUN npm run build

FROM alpine:3.25
RUN apk add --no-cache qbittorrent-nox
COPY --from=vuetorrent-builder --chmod=555 /src/vuetorrent /vuetorrent
COPY --chmod=644 .cloner-image/qBittorrent.conf /qBittorrent.conf
COPY --chmod=755 .cloner-image/entrypoint.sh /entrypoint.sh
ENV HOME=/root USER=root
VOLUME ["/root/.config/qBittorrent", "/root/.local/share/data/qBittorrent", "/root/Downloads"]
EXPOSE 3044
ENTRYPOINT ["/entrypoint.sh"]
