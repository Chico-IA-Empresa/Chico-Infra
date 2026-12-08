FROM docker.io/library/caddy@sha256:9ee998103a2bc0d4392bbe9738b4069da1562d6920b3cd8088cfd098a8270120
RUN apk add --no-cache --upgrade 'brotli-libs=1.2.1-r0' \
    && setcap -r /usr/bin/caddy
