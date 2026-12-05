# syntax=docker/dockerfile:1
# check=error=true

# Marketing site — static Astro build served by Nginx.
# Production: docker build -t yagye_web .          → Nginx on :80
# Dev:        docker build --target development .   → astro dev on :4321

ARG NODE_VERSION=22

# ── Stage 0: dev (hot-reload, source mounted as volume) ───────────────────────
FROM node:${NODE_VERSION}-alpine AS development

WORKDIR /app
COPY package.json package-lock.json* ./
RUN npm ci
# Source is mounted at runtime via docker-compose volume; node_modules stay in image.
EXPOSE 4321
CMD ["npm", "run", "dev", "--", "--host", "0.0.0.0"]

# ── Stage 1: build ────────────────────────────────────────────────────────────
FROM node:${NODE_VERSION}-alpine AS builder

WORKDIR /app

COPY package.json package-lock.json* ./
RUN npm ci --prefer-offline

COPY . .
RUN npm run build

# ── Stage 2: serve ────────────────────────────────────────────────────────────
FROM nginx:alpine AS runner

COPY --from=builder /app/dist /usr/share/nginx/html
# 00- prefix ensures the log_format (http-context) loads before default.conf's server block
COPY nginx_log_format.conf /etc/nginx/conf.d/00-log-format.conf
COPY nginx.conf /etc/nginx/conf.d/default.conf

EXPOSE 80
CMD ["nginx", "-g", "daemon off;"]
