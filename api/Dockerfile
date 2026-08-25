FROM node:alpine AS builder

WORKDIR /app

COPY api/package.json api/package-lock.json* ./
RUN npm ci

COPY api/tsconfig.json ./
COPY api/src/ ./src/
COPY api/scripts/ ./scripts/
RUN sed -i 's|\.\./src/|\.\./dist/|g' scripts/*.ts

RUN npm run build


FROM ghcr.io/cirruslabs/flutter:3.44.8 AS web-builder

WORKDIR /mobile

COPY mobile/pubspec.yaml mobile/pubspec.lock* ./
RUN flutter pub get

COPY mobile/ ./
RUN flutter build web --release


FROM node:alpine AS runner

ARG VERSION=dev
LABEL org.opencontainers.image.version="${VERSION}"

WORKDIR /app

COPY api/package.json api/package-lock.json* ./
RUN npm ci --omit=dev && npm install tsx drizzle-kit

COPY --from=builder /app/dist ./dist
COPY --from=builder /app/scripts ./scripts
COPY --from=web-builder /mobile/build/web ./web
COPY api/drizzle.config.ts ./
COPY api/drizzle/ ./drizzle/
COPY api/entrypoint.sh ./
RUN chmod +x entrypoint.sh

EXPOSE 3000

CMD ["./entrypoint.sh"]

