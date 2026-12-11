#!/bin/bash
set -euo pipefail

# k8s-security/records.txt 에서 영역 파일 두 개를 만든다
# - db.aim.test : 정방향 (A)
# - db.192.0.2  : 역방향 (PTR)
# - 내용이 바뀐 영역만 SOA serial(YYYYMMDDnn)을 올린다 (바뀌지 않으면 그대로)
#
# 사용법
#   bash scripts/gen-zones.sh          영역 파일 생성
#   bash scripts/gen-zones.sh --check  생성 결과와 저장소 파일이 다르면 실패 (생성 누락 확인)

cd "$(dirname "$0")/.."

DIR=k8s-security
RECORDS=$DIR/records.txt
ZONE=aim.test
REV_NET=192.0.2                       # 역방향 대상 /24 대역
REV_ZONE=2.0.192.in-addr.arpa
NS=ns1.$ZONE.
MAIL=admin.$ZONE.
TTL=60
SOA_TIMERS="7200 3600 1209600 60"

mode=${1:-write}
[[ "$mode" == write || "$mode" == --check ]] || { echo "사용법: $0 [--check]" >&2; exit 2; }

# records.txt 읽기 (주석과 빈 줄 제외) + 형식 검사
mapfile -t lines < <(grep -vE '^[[:space:]]*(#|$)' "$RECORDS")
for l in "${lines[@]}"; do
    read -r name ip extra <<<"$l"
    if [[ -n "${extra:-}" || ! "$name" =~ ^(\*\.)?[a-z0-9]([a-z0-9.-]*[a-z0-9])?$ \
          || ! "$ip" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]]; then
        echo "records.txt 형식 오류: $l" >&2
        exit 1
    fi
done

forward_body() {
    echo "@        IN NS  $NS"
    for l in "${lines[@]}"; do
        read -r name ip <<<"$l"
        printf '%-8s IN A   %s\n' "$name" "$ip"
    done
}

reverse_body() {
    echo "@   IN NS  $NS"
    declare -A seen=()
    for l in "${lines[@]}"; do
        read -r name ip <<<"$l"
        [[ "$name" == \** ]] && continue            # 와일드카드는 PTR 없음
        [[ "$ip" == "$REV_NET".* ]] || continue     # 역방향 대역 밖은 제외
        last=${ip##*.}
        [[ -n "${seen[$last]:-}" ]] && continue     # 같은 IP는 첫 이름만
        seen[$last]=1
        printf '%-3s IN PTR %s.%s.\n' "$last" "$name" "$ZONE"
    done
}

# 영역 파일 내용 만들기: $1=제목 $2=origin $3=serial, 표준입력=레코드
render() {
    echo "; $1"
    echo "; 자동 생성 파일: 직접 고치지 말고 $RECORDS 를 고친 뒤 scripts/gen-zones.sh 실행"
    echo "\$ORIGIN $2."
    echo "\$TTL $TTL"
    echo "@        IN SOA $NS $MAIL ( $3 $SOA_TIMERS )"
    cat
}

# 내용이 같으면 기존 serial 유지, 다르면 max(오늘01, 기존+1)
build() {
    local file=$1 title=$2 origin=$3 body=$4 old new today
    old=$(grep -oE 'SOA .*\( *[0-9]+' "$file" 2>/dev/null | grep -oE '[0-9]+$' || echo 0)
    new=$(render "$title" "$origin" "$old" <<<"$body")
    if [[ -f "$file" && "$new" == "$(cat "$file")" ]]; then
        printf '%s\n' "$new"
        return
    fi
    today=$(( $(date +%Y%m%d) * 100 + 1 ))
    (( old + 1 > today )) && today=$(( old + 1 ))
    render "$title" "$origin" "$today" <<<"$body"
}

fwd=$(build "$DIR/db.aim.test" "$ZONE 정방향 영역 (이름 -> IP)" "$ZONE" "$(forward_body)")
rev=$(build "$DIR/db.192.0.2" "$REV_NET.0/24 역방향 영역 (IP -> 이름, PTR)" "$REV_ZONE" "$(reverse_body)")

if [[ "$mode" == --check ]]; then
    stale=0
    [[ "$fwd" == "$(cat "$DIR/db.aim.test" 2>/dev/null)" ]] || { echo "갱신 필요: $DIR/db.aim.test" >&2; stale=1; }
    [[ "$rev" == "$(cat "$DIR/db.192.0.2" 2>/dev/null)" ]] || { echo "갱신 필요: $DIR/db.192.0.2" >&2; stale=1; }
    if [[ $stale -ne 0 ]]; then
        echo "records.txt 변경 후 생성하지 않았습니다: bash scripts/gen-zones.sh 실행 후 커밋해 주세요" >&2
        exit 1
    fi
    echo "ZONES_UP_TO_DATE"
    exit 0
fi

printf '%s\n' "$fwd" > "$DIR/db.aim.test"
printf '%s\n' "$rev" > "$DIR/db.192.0.2"
grep -h 'SOA' "$DIR/db.aim.test" "$DIR/db.192.0.2"
echo "ZONES_GENERATED"
