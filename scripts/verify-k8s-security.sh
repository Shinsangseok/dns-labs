#!/bin/bash
set -eu

# STEP 16 검증: NetworkPolicy(라벨) + CoreDNS acl(대역)
# - acl-allow: UDP/TCP 모두 NOERROR
# - acl-block: UDP/TCP 모두 timeout, CoreDNS 로그·메트릭에 기록 없음 (도달 전 차단)

cd "$(dirname "$0")/.."

CONTEXT="kind-kind"
NAMESPACE="dns-lab-security"
K=(kubectl --context "$CONTEXT" -n "$NAMESPACE")

SVC=$("${K[@]}" get svc infra-coredns -o jsonpath='{.spec.clusterIP}')
POD=$("${K[@]}" get pod -l app=infra-coredns -o jsonpath='{.items[0].status.podIP}')
echo "svc=$SVC pod=$POD"

query() {
    "${K[@]}" exec "$1" -- dig @"$2" git.aim.test A "$3" +time=2 +tries=1 2>&1 \
        | grep -oE 'status: [A-Z]+|timed out|no servers' | head -1 || true
}

log_count() {
    "${K[@]}" logs deploy/infra-coredns 2>/dev/null | grep -c "$1" || true
}

ALLOW_IP=$("${K[@]}" get pod acl-allow -o jsonpath='{.status.podIP}')
BLOCK_IP=$("${K[@]}" get pod acl-block -o jsonpath='{.status.podIP}')
echo "acl-allow=$ALLOW_IP acl-block=$BLOCK_IP"

allow_before=$(log_count "\] $ALLOW_IP:")
block_before=$(log_count "\] $BLOCK_IP:")

fail=0
for target in "$SVC" "$POD"; do
    for proto in +notcp +tcp; do
        a=$(query acl-allow "$target" "$proto")
        b=$(query acl-block "$target" "$proto")
        echo "$target $proto  allow=[$a]  block=[$b]"
        [[ "$a" == "status: NOERROR" ]] || fail=1
        [[ "$b" == *"timed out"* || "$b" == *"no servers"* ]] || fail=1
    done
done

sleep 1
allow_after=$(log_count "\] $ALLOW_IP:")
block_after=$(log_count "\] $BLOCK_IP:")
echo "coredns log: allow +$((allow_after - allow_before)), block +$((block_after - block_before))"

[[ $((allow_after - allow_before)) -eq 4 ]] || fail=1
[[ $((block_after - block_before)) -eq 0 ]] || fail=1

if [[ $fail -ne 0 ]]; then
    echo "K8S_NETWORK_ACL_FAIL" >&2
    exit 1
fi

echo "K8S_NETWORK_ACL_PASS"
