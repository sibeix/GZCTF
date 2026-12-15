# Use the official runtime, healthcheck, workdir, environment and entrypoint for this source revision.
FROM gztime/gzctf:v1.10.1@sha256:c83520e5aa3499c045efc351a09627767b24c24f4aa9e526a51d3c6725036557
ARG TARGETARCH
ARG REVISION
ARG BUILD_TIME
ARG VERSION
LABEL org.opencontainers.image.source="https://github.com/sibeix/GZCTF" \
      org.opencontainers.image.url="https://github.com/sibeix/GZCTF/tree/${REVISION}" \
      org.opencontainers.image.title="sibeix/GZCTF (multi-port fork)" \
      org.opencontainers.image.description="Unofficial multi-port build based on https://github.com/GZTimeWalker/GZCTF" \
      org.opencontainers.image.licenses="AGPL-3.0-only AND LicenseRef-GZCTF-Restricted" \
      org.opencontainers.image.revision="${REVISION}" \
      org.opencontainers.image.version="${VERSION}" \
      org.opencontainers.image.created="${BUILD_TIME}"
COPY --chown=$APP_UID:$APP_UID publish/$TARGETARCH/ /app/
COPY notices/ /app/notices/
