FROM node:alpine AS builder

WORKDIR /app

COPY api/package.json api/package-lock.json* ./
RUN npm ci

COPY api/tsconfig.json ./
COPY api/src/ ./src/
COPY api/scripts/ ./scripts/
RUN sed -i 's|\.\./src/|\.\./dist/|g' scripts/*.ts

RUN npm run build


FROM debian:bookworm-slim AS web-builder

ARG FLUTTER_VERSION=3.47.1
ENV FLUTTER_HOME=/opt/flutter
ENV PATH="${FLUTTER_HOME}/bin:${PATH}"

RUN apt-get update \
	&& apt-get install -y --no-install-recommends \
		ca-certificates \
		curl \
		git \
		unzip \
		xz-utils \
	&& rm -rf /var/lib/apt/lists/*

RUN curl -fsSL "https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/flutter_linux_${FLUTTER_VERSION}-stable.tar.xz" \
	| tar -xJ -C /opt

RUN git config --global --add safe.directory /opt/flutter

WORKDIR /mobile

COPY mobile/pubspec.yaml mobile/pubspec.lock* ./
COPY mobile/packages/ ./packages/
RUN flutter pub get

COPY mobile/ ./
RUN flutter build web --release


FROM node:alpine AS runner

ARG VERSION=dev
LABEL org.opencontainers.image.version="${VERSION}"

WORKDIR /app

COPY api/package.json api/package-lock.json* ./
RUN npm ci --omit=dev && npm install tsx && npm cache clean --force

COPY --from=builder /app/dist ./dist
COPY --from=builder /app/scripts ./scripts
COPY --from=web-builder /mobile/build/web ./web
COPY api/drizzle.config.ts ./
COPY api/drizzle/ ./drizzle/
COPY api/entrypoint.sh ./
RUN chmod +x entrypoint.sh

EXPOSE 3000

CMD ["./entrypoint.sh"]
