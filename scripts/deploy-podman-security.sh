#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

network=dns-lab-acl-net
container=dns-lab-coredns-security
image=docker.io/coredns/coredns:1.15.0
server_ip=172.29.53.54

if ! podman network exists "$network"; then
    echo "STEP13 ACL 네트워크를 먼저 확인해 주세요: $network" >&2
    exit 1
fi

if podman container exists "$container"; then
    echo "기존 컨테이너 확인: $container"
else
    test -r configs/security/Corefile
    test -r configs/security/hosts
    podman run -d --name "$container" --pull=never \
        --network "$network" --ip "$server_ip" \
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
