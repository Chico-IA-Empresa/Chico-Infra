FROM docker.io/library/postgres@sha256:5b14fc9616acf889e2ed93fb21c5c74a2dbc905ee73950a5bae31a0f6c81f5ce
ENV GOSU_VERSION=1.20
COPY --chmod=0755 gosu-arm64 /usr/local/bin/gosu
