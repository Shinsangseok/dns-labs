#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

network=dns-lab-acl-net
container=dns-lab-coredns-security
image=docker.io/coredns/coredns:1.15.0
server_ip=172.29.53.54

# 메트릭 공개 설정
# - METRICS_BIND를 비우면 메트릭 포트를 공개하지 않는다 (기본값)
# - 지정하면 메트릭 전용 네트워크를 추가하고 해당 주소의 9153에만 공개한다
#   예: METRICS_BIND=10.60.0.74 bash scripts/deploy-podman-security.sh
metrics_network=dns-lab-metrics-net
metrics_subnet=172.29.54.0/24
metrics_bind=${METRICS_BIND:-}

if ! podman network exists "$network"; then
    echo "STEP13 ACL 네트워크를 먼저 확인해 주세요: $network" >&2
    exit 1
fi

if podman container exists "$container"; then
    echo "기존 컨테이너 확인: $container"
else
    test -r configs/security/Corefile
    test -r configs/security/hosts

    run_args=(--network "$network:ip=$server_ip")

    if [[ -n "$metrics_bind" ]]; then
        if ! podman network exists "$metrics_network"; then
            podman network create --driver bridge \
                --subnet "$metrics_subnet" --disable-dns "$metrics_network"
        fi
        run_args+=(--network "$metrics_network" -p "$metrics_bind:9153:9153/tcp")
    fi

    podman run -d --name "$container" --pull=never \
        "${run_args[@]}" \
        --memory 128m --cpus 0.5 \
        -v "$PWD/configs/security:/etc/coredns:ro,Z" \
        "$image" -conf /etc/coredns/Corefile
fi

state=$(podman inspect --format '{{.State.Status}}' "$container")
actual_ip=$(podman inspect --format '{{with index .NetworkSettings.Networks "dns-lab-acl-net"}}{{.IPAddress}}{{end}}' "$container")

if [[ "$state" != running || "$actual_ip" != "$server_ip" ]]; then
    echo "확인 필요: $container 상태=$state IP=$actual_ip" >&2
    exit 1
fi

echo "PODMAN_SECURITY_CONTAINER_PASS: $container $actual_ip"

if [[ -n "$metrics_bind" ]]; then
    published=$(podman port "$container" 9153/tcp 2>/dev/null || true)

    if [[ "$published" != "$metrics_bind:9153" ]]; then
        echo "확인 필요: 메트릭 공개 주소=${published:-없음} (기대: $metrics_bind:9153)" >&2
        echo "기존 컨테이너가 메트릭 공개 없이 생성된 경우 재생성이 필요합니다." >&2
        exit 1
    fi

    echo "PODMAN_SECURITY_METRICS_PASS: $published"
fi
