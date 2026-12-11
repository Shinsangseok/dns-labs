#!/bin/bash
set -eu

# 영역 파일(file 플러그인) 응답 검증
# - records.txt의 모든 레코드를 실제 질의로 확인한다
#   일반 이름: A(이름 -> IP)와 PTR(IP -> 이름)이 서로 맞는지
#   와일드카드: 임의의 이름 두 개가 같은 IP로 응답하는지
# - 등록되지 않은 이름: NXDOMAIN (hosts 플러그인은 SERVFAIL이었다)
# - 관리하지 않는 영역(google.com): REFUSED
# 질의는 acl-allow Pod에서 Service IP로 보낸다

cd "$(dirname "$0")/.."

CONTEXT="kind-kind"
NAMESPACE="dns-lab-security"
K=(kubectl --context "$CONTEXT" -n "$NAMESPACE")

SVC=$("${K[@]}" get svc infra-coredns -o jsonpath='{.spec.clusterIP}')
echo "svc=$SVC"

# 배포 직후에는 기존 Pod가 종료 중이라 첫 질의가 응답을 못 받을 수 있다
# - 기존 Pod가 모두 사라지고 새 Pod가 응답할 때까지 최대 30초 기다린다
for _ in $(seq 1 30); do
    pods=$("${K[@]}" get pod -l app=infra-coredns --no-headers 2>/dev/null | wc -l)
    status=$("${K[@]}" exec acl-allow -- dig @"$SVC" git.aim.test A +time=1 +tries=1 2>&1 \
        | grep -oE 'status: [A-Z]+' || true)
    [[ "$pods" -eq 1 && -n "$status" ]] && break
    sleep 1
done

fail=0

check() {
    local name=$1 type=$2 want_status=$3 want_answer=$4
    local out status answer
    out=$("${K[@]}" exec acl-allow -- dig @"$SVC" "$name" "$type" +time=2 +tries=1 2>&1 || true)
    status=$(grep -oE 'status: [A-Z]+' <<<"$out" | head -1 | cut -d' ' -f2)
    answer=$("${K[@]}" exec acl-allow -- dig @"$SVC" "$name" "$type" +short +time=2 +tries=1 2>/dev/null | head -1 || true)

    local result=PASS
    [[ "$status" == "$want_status" ]] || result=FAIL
    [[ -z "$want_answer" || "$answer" == "$want_answer" ]] || result=FAIL
    [[ "$result" == PASS ]] || fail=1

    printf '%-4s %-28s %-4s status=%-9s answer=%s\n' \
        "$result" "$name" "$type" "${status:-없음}" "${answer:--}"
}

bash scripts/gen-zones.sh --check

REV_NET=192.0.2
declare -A ptr_seen=()

while read -r name ip <&3; do
    if [[ "$name" == \** ]]; then
        base=${name#\*.}
        check "test.$base.aim.test" A NOERROR "$ip"
        check "a.b.$base.aim.test"  A NOERROR "$ip"
        continue
    fi

    check "$name.aim.test" A NOERROR "$ip"

    # 역방향 대역 안의 IP는 첫 이름으로 PTR이 있어야 한다
    if [[ "$ip" == "$REV_NET".* && -z "${ptr_seen[$ip]:-}" ]]; then
        ptr_seen[$ip]=1
        IFS=. read -r o1 o2 o3 o4 <<<"$ip"
        check "$o4.$o3.$o2.$o1.in-addr.arpa" PTR NOERROR "$name.aim.test."
    fi
done 3< <(grep -vE '^[[:space:]]*(#|$)' k8s-security/records.txt)

check nothing.aim.test  A NXDOMAIN ""
check google.com        A REFUSED  ""

if [[ $fail -ne 0 ]]; then
    echo "K8S_ZONE_FAIL" >&2
    exit 1
fi

echo "K8S_ZONE_PASS"
