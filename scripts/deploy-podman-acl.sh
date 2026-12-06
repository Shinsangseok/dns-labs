#!/bin/bash
set -eu

cd "$(dirname "$0")/.."

DNS_IMAGE="docker.io/coredns/coredns:1.15.0"
CLIENT_IMAGE="docker.io/library/python:3.11-slim"

NETWORK="dns-lab-acl-net"
DNS_CONTAINER="dns-lab-coredns-acl"
ALLOW_CONTAINER="dns-lab-acl-allow"
BLOCK_CONTAINER="dns-lab-acl-block"

# 기존 ACL 환경 보호
if podman network exists "$NETWORK"; then
    echo "기존 ACL 네트워크 존재: 변경하지 않음"

    for CONTAINER in "$DNS_CONTAINER" "$ALLOW_CONTAINER" "$BLOCK_CONTAINER"; do
        if ! podman container exists "$CONTAINER"; then
            echo "컨테이너 누락: $CONTAINER"
            exit 1
        fi

        if [ "$(podman inspect --format '{{.State.Running}}' "$CONTAINER")" != "true" ]; then
            echo "컨테이너 실행 상태 확인 필요: $CONTAINER"
            exit 1
        fi
    done

    podman ps -a --filter name=dns-lab-acl
    echo "EXISTING_ACL_ENVIRONMENT_PASS"
    exit 0
fi

# 기존 컨테이너 이름 충돌 방지
for CONTAINER in "$DNS_CONTAINER" "$ALLOW_CONTAINER" "$BLOCK_CONTAINER"; do
    if podman container exists "$CONTAINER"; then
        echo "기존 컨테이너 존재: $CONTAINER"
        exit 1
    fi
done

# 폐쇄망 환경 사전 검증
podman image exists "$DNS_IMAGE"
podman image exists "$CLIENT_IMAGE"

test -r configs/acl/Corefile
test -r configs/acl/hosts

# ACL 전용 네트워크 생성
podman network create \
    --driver bridge \
    --subnet 172.29.53.0/24 \
    --gateway 172.29.53.1 \
    --internal \
    --disable-dns \
    "$NETWORK"

# CoreDNS 실행
podman run -d \
    --name "$DNS_CONTAINER" \
    --pull=never \
    --network "$NETWORK" \
    --ip 172.29.53.53 \
    -v "$PWD/configs/acl:/etc/coredns:ro,Z" \
    "$DNS_IMAGE" \
    -conf /etc/coredns/Corefile

# 허용 클라이언트 실행
podman run -d \
    --name "$ALLOW_CONTAINER" \
    --pull=never \
    --network "$NETWORK" \
    --ip 172.29.53.10 \
    --entrypoint sleep \
    "$CLIENT_IMAGE" infinity

# 차단 클라이언트 실행
podman run -d \
    --name "$BLOCK_CONTAINER" \
    --pull=never \
    --network "$NETWORK" \
    --ip 172.29.53.20 \
    --entrypoint sleep \
    "$CLIENT_IMAGE" infinity

# 실행 상태 확인
podman ps -a --filter name=dns-lab-acl
podman logs --tail 20 "$DNS_CONTAINER"
