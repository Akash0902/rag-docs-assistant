FROM node:24-bookworm-slim AS build
WORKDIR /web
COPY package*.json ./
RUN npm ci --no-fund --no-audit
COPY index.html vite.config.js ./
COPY src/ src/
RUN npm run build
FROM nginxinc/nginx-unprivileged:stable-alpine
USER 0
COPY --from=build /web/dist/ /usr/share/nginx/html/
ARG COLOR
WORKDIR /usr/share/nginx/html
RUN case "$COLOR" in blue) bg='#184bb2';; green) bg='#087653';; *) exit 1;; esac && \
    echo "$COLOR" >release.txt && \
    sed -i "s|</body>|<div style='position:fixed;top:0;left:50%;transform:translateX(-50%);background:$bg;color:white;padding:2px 12px;border-radius:0 0 8px 8px;font:600 11px sans-serif;z-index:999;pointer-events:none'>NOVA · $COLOR</div></body>|" index.html && grep -q "NOVA · $COLOR" index.html
USER 101
