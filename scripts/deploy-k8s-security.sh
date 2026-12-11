#!/bin/bash
set -eu

cd "$(dirname "$0")/.."

CONTEXT="kind-kind"
NAMESPACE="dns-lab-security"

K=(kubectl --context "$CONTEXT")

# 영역 파일이 records.txt와 일치하는지 확인 (생성 누락 시 배포 중단)
bash scripts/gen-zones.sh --check

# 네임스페이스 및 테스트 클라이언트 생성
"${K[@]}" apply -f k8s-security/namespace.yaml
"${K[@]}" apply -f k8s-security/clients.yaml

# 클라이언트 준비 상태 확인
"${K[@]}" -n "$NAMESPACE" wait \
    --for=condition=Ready \
    pod/acl-allow pod/acl-block \
    --timeout=120s

# 클러스터 Pod 대역 조회
# - CoreDNS acl은 Pod 대역 단위로 허용하고, Pod 단위 제어는 NetworkPolicy(라벨)가 맡는다
# - Pod IP는 재시작 시 바뀌므로 acl에 개별 Pod IP를 쓰지 않는다
# - POD_CIDR를 지정하면 조회 대신 해당 값을 사용한다
POD_CIDR=${POD_CIDR:-$("${K[@]}" -n kube-system get pod \
    -l component=kube-controller-manager \
    -o jsonpath='{.items[0].spec.containers[0].command}' \
    | grep -oE -- '--cluster-cidr=[0-9./]+' | cut -d= -f2 | cut -d, -f1 || true)}

if [[ ! "$POD_CIDR" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+/[0-9]+$ ]]; then
    echo "Pod 대역 조회 실패: POD_CIDR=<대역> 으로 지정해 주세요" >&2
    exit 1
fi

echo "POD_CIDR=$POD_CIDR"

# 원본 설정 보호를 위한 임시 디렉터리
WORKDIR=$(mktemp -d)
trap 'rm -rf "$WORKDIR"' EXIT

cp k8s-security/* "$WORKDIR/"

# Pod 대역을 임시 Corefile의 acl 허용 대상에 반영
# - Kubernetes는 k8s-security/Corefile(영역 파일 방식)을 쓴다
# - Podman(dns-01)은 configs/security/Corefile을 그대로 쓴다 (이 스크립트와 무관)
sed "s|10\.244\.0\.0/16|${POD_CIDR}|" \
    k8s-security/Corefile > "$WORKDIR/Corefile"
grep -Fx "        allow net ${POD_CIDR}" "$WORKDIR/Corefile"

# 배포 설정 검증
"${K[@]}" apply --dry-run=server -k "$WORKDIR"

# ACL CoreDNS 배포
"${K[@]}" apply -k "$WORKDIR"

"${K[@]}" -n "$NAMESPACE" rollout status \
    deployment/infra-coredns --timeout=120s

"${K[@]}" -n "$NAMESPACE" get pods,svc,networkpolicy -o wide

echo "K8S_SECURITY_DEPLOY_PASS"
