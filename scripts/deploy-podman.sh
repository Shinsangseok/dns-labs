#!/bin/bash
set -eu

# 리포지토리 경로 자동 확인
cd "$(dirname "$0")/.."

IMAGE="docker.io/coredns/coredns:1.15.0"
CONTAINER="dns-lab-coredns"

# 기존 컨테이너 보호
if podman container exists "$CONTAINER"; then
    echo "기존 컨테이너 존재: 변경하지 않음"
    podman ps -a --filter name="$CONTAINER"
    exit 0
fi

# CoreDNS 실행
podman run -d \
    --name "$CONTAINER" \
    --pull=never \
    -p 127.0.0.1:1053:53/tcp \
    -p 127.0.0.1:1053:53/udp \
    -v "$PWD/configs:/etc/coredns:ro,Z" \
    "$IMAGE" \
    -conf /etc/coredns/Corefile
