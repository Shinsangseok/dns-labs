#!/bin/bash
set -eu

# 영역 파일(file 플러그인) 응답 검증
# - 등록된 이름: NOERROR + 등록된 IP
# - 등록되지 않은 이름: NXDOMAIN (hosts 플러그인은 SERVFAIL이었다)
# - 와일드카드 *.apps: 어떤 이름이든 NOERROR + 192.0.2.80
# - 역방향(PTR): IP로 이름 조회
# - 관리하지 않는 영역(google.com): REFUSED
# 질의는 acl-allow Pod에서 Service IP로 보낸다

cd "$(dirname "$0")/.."

CONTEXT="kind-kind"
NAMESPACE="dns-lab-security"
K=(kubectl --context "$CONTEXT" -n "$NAMESPACE")

SVC=$("${K[@]}" get svc infra-coredns -o jsonpath='{.spec.clusterIP}')
echo "svc=$SVC"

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

check git.aim.test             A   NOERROR  192.0.2.10
check jenkins.aim.test         A   NOERROR  192.0.2.30
check nothing.aim.test         A   NXDOMAIN ""
check grafana.apps.aim.test    A   NOERROR  192.0.2.80
check a.b.apps.aim.test        A   NOERROR  192.0.2.80
check 10.2.0.192.in-addr.arpa  PTR NOERROR  git.aim.test.
check google.com               A   REFUSED  ""

if [[ $fail -ne 0 ]]; then
    echo "K8S_ZONE_FAIL" >&2
    exit 1
fi

echo "K8S_ZONE_PASS"
