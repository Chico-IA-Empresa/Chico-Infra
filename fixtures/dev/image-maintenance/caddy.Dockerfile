FROM docker.io/library/caddy@sha256:9ee998103a2bc0d4392bbe9738b4069da1562d6920b3cd8088cfd098a8270120
# zlib 1.4-r0: CVE-2026-4738 (MEDIUM no Trivy, CRITICAL no scan básico do ECR). O binário do Caddy é
# recompilado no review.sh com klauspost/compress v1.20.2 e x/net v0.62.0 (HIGH do run 48880830292).
# Pacotes Alpine com correção publicada para os HIGH da revisão de 08/12 (run 48180136120):
# busybox/ssl_client CVE-2026-140044 (r32) e OpenSSL CVE-2026-107494/124709 (3.5.10).
RUN apk add --no-cache --upgrade 'brotli-libs=1.2.1-r0' \
    'busybox=1.37.0-r32' 'busybox-binsh=1.37.0-r32' 'ssl_client=1.37.0-r32' \
    'libcrypto3=3.5.10-r0' 'libssl3=3.5.10-r0' 'zlib=1.4-r0'
COPY --chmod=0755 caddy-arm64 /usr/bin/caddy
