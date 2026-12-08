#!/bin/bash
set -eu

cd "$(dirname "$0")/.."

CONTEXT="kind-kind"
NAMESPACE="dns-lab-security"

K=(kubectl --context "$CONTEXT")

# 네임스페이스 및 테스트 클라이언트 생성
"${K[@]}" apply -f k8s-security/namespace.yaml
"${K[@]}" apply -f k8s-security/clients.yaml

# 클라이언트 준비 상태 확인
"${K[@]}" -n "$NAMESPACE" wait \
    --for=condition=Ready \
    pod/acl-allow pod/acl-block \
    --timeout=120s

# 실제 Pod IP 조회
ALLOW_IP=$("${K[@]}" -n "$NAMESPACE" get pod acl-allow \
    -o jsonpath='{.status.podIP}')

BLOCK_IP=$("${K[@]}" -n "$NAMESPACE" get pod acl-block \
    -o jsonpath='{.status.podIP}')

test -n "$ALLOW_IP"
test -n "$BLOCK_IP"
test "$ALLOW_IP" != "$BLOCK_IP"

echo "ALLOW_IP=$ALLOW_IP"
echo "BLOCK_IP=$BLOCK_IP"

# 원본 설정 보호를 위한 임시 디렉터리
WORKDIR=$(mktemp -d)
trap 'rm -rf "$WORKDIR"' EXIT

cp k8s-security/* "$WORKDIR/"

# 실제 허용 IP를 임시 Corefile에 반영
sed "s|172\.29\.53\.10/32|${ALLOW_IP}/32|" \
    configs/security/Corefile > "$WORKDIR/Corefile"
grep -Fx "        allow net ${ALLOW_IP}/32" "$WORKDIR/Corefile"

# 배포 설정 검증
"${K[@]}" apply --dry-run=server -k "$WORKDIR"

# ACL CoreDNS 배포
"${K[@]}" apply -k "$WORKDIR"

"${K[@]}" -n "$NAMESPACE" rollout status \
    deployment/infra-coredns --timeout=120s

"${K[@]}" -n "$NAMESPACE" get pods,svc -o wide

echo "K8S_SECURITY_DEPLOY_PASS"
