FROM node:22-bookworm-slim AS frontend
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates && rm -rf /var/lib/apt/lists/*
WORKDIR /frontend
COPY package.json package-lock.json ./
COPY apps/frontend/package.json apps/frontend/package.json
RUN npm ci
COPY apps/frontend/elm.json apps/frontend/elm.json
COPY apps/frontend/src/ apps/frontend/src/
COPY apps/frontend/www/ apps/frontend/www/
RUN npm run build

FROM fpco/stack-build:lts
ARG PROJECT_NAME=warp-t04-stocks
WORKDIR /app
COPY stack.yaml stack.yaml.lock ./
COPY packages/ packages/
COPY apps/backend/ apps/backend/
COPY --from=frontend /frontend/apps/frontend/www/ /app/www/
ENV FRONTEND_ASSETS_DIR=/app/www
RUN stack setup --no-docker && stack build --dependencies-only --no-docker
RUN stack install --no-docker --local-bin-path /app/bin
RUN cp /app/bin/${PROJECT_NAME}-exe /app/bin/app-exe
EXPOSE 8000
CMD ["/app/bin/app-exe"]
