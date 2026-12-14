# DNS Labs

> **2026-12-14 별도 환경 검증:** CNC WearPoint Terminal-lab에서 Infra CoreDNS, Jenkins/Buildah, Zot, Kubernetes/CRI-O 통합 및 프로세스 자동 복구 검증을 완료했다. [Terminal-lab 검증 문서](./docs/terminal-lab/README.md)에서 구성·근거·운영 제약을 확인한다. 아래 기존 kind/dns-01 실습의 설정 및 로드맵은 별도 검증 범위이며 변경하지 않는다.

## 1. DNS란?

Domain Name System의 약자로, 도메인 이름을 IP 주소로 해석하는 시스템이다.

예: `git.aim.test` → `192.168.10.11`

## 2. 구축 목적

- 완전 폐쇄망에서 외부 DNS 의존성 제거
- IP 대신 도메인으로 내부 서비스 접근
- 온프레미스에서 클라우드로 확장 가능한 DNS 환경 구축

## 3. CoreDNS 선정 이유

- **표준성:** CNCF Graduated 프로젝트
- **호환성:** Kubernetes 기본 DNS 솔루션
- **이식성:** 특정 클라우드에 종속되지 않음
- **확장성:** 플러그인 기반 기능 확장
- **모니터링:** Prometheus 연동 지원

## 4. DNS 역할 구분

| 구분 | 역할 |
|---|---|
| Infrastructure DNS | Gitea, Zot, Jenkins 등 내부 인프라 도메인 관리 |
| Cluster DNS | Kubernetes 내부 Service 이름 해석 |

클러스터 장애에도 인프라 DNS가 독립적으로 동작하도록 분리한다.

### 분리 이유

인프라 DNS는 평소에도 항상 인프라 주소에 응답하는 주 DNS이며, 예비 서버가 아니다.
분리의 목적은 클러스터 장애 시 복구에 필요한 주소를 계속 제공하는 것이다.

- 클러스터 복구에는 Gitea(설정), Registry(이미지), Jenkins(재배포) 주소가 필요하다.
- 인프라 DNS가 클러스터 안에 있으면 "복구하려면 DNS가 필요하고, DNS가 뜨려면 클러스터가 필요한" 순환 의존이 생긴다.
- 완전 폐쇄망에서는 외부 공용 DNS로 우회할 수 없어 이 순환을 피해야 한다.

| 상황 | VM·PC의 인프라 주소 조회 | 클러스터 Pod의 조회 |
|---|---|---|
| 클러스터 전체 장애 | 정상 | Pod 없음 |
| 클러스터 정상, 클러스터 DNS 장애 | 정상 | 실패 (클러스터 DNS에만 질의) |
| 클러스터 정상, 인프라 DNS 장애 | 실패 | 서비스 이름만 정상 |

- 인프라 DNS는 클러스터 DNS의 예비가 아니다. 클러스터 DNS 장애는 클러스터 안에서 해결한다.
- 인프라 DNS 자체의 단일 장애 지점은 이중화(STEP 19)로 해결한다.

### 근거

| 출처 | 내용 |
|---|---|
| [Kubernetes: DNS 서비스 사용자 정의하기](https://kubernetes.io/ko/docs/tasks/administer-cluster/dns-custom-nameservers/) | 클러스터 DNS(CoreDNS)가 `forward`로 특정 도메인을 클러스터 밖 DNS에 넘기는 스텁 도메인 구성을 표준 예시로 제시 |
| [Red Hat OpenShift: User-provisioned infrastructure](https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/html/installing_on_bare_metal/user-provisioned-infrastructure) | 클러스터 설치 전에 API, 앱, 노드의 DNS 레코드가 준비되어 있어야 함 |
| [RFC 2182 (BCP 16)](https://www.rfc-editor.org/rfc/rfc2182.html) 3.1, 3.2절 | 하나의 장애로 모든 DNS 서버가 멈추지 않도록 분산 배치하고, 같은 건물·방·LAN 구간에 모두 두지 않음 |

Kubernetes 문서 예시(Consul DNS 서버로 전달):

```
consul.local:53 {
    errors
    cache 30
    forward . 10.150.0.1
}
```

이 프로젝트에 적용하면 클러스터 DNS가 `aim.test`를 인프라 DNS로 전달하는 구조가 된다.
Pod는 클러스터 DNS에만 질의하고, 클러스터 DNS가 인프라 DNS의 응답을 전달한다.
이 전달 설정은 아직 적용하지 않았으며, 인프라 DNS ACL에 클러스터 노드 주소 허용과 함께 진행한다.

참고 사례: [Meta 2021.10 장애](https://engineering.fb.com/2021/10/05/networking-traffic/outage-details/) · [Roblox 2021.10 장애](https://about.roblox.com/newsroom/2022/01/roblox-return-to-service-10-28-10-31-2021) (복구·관측 도구가 장애 시스템에 의존한 사례)

### DNS 서버를 두는 이유 (hosts 파일과 비교)

DNS는 **전화번호부**다. 이름(`zot.aim.test`)을 물으면 주소(IP)를 알려 준다.
같은 일을 각 기기의 hosts 파일로도 할 수 있지만, 관리 방식이 다르다.

| 구분 | hosts 파일 | DNS 서버 (dns-01) |
|---|---|---|
| 주소를 어디에 적나 | 모든 기기(노드, PC)에 각각 | dns-01 한 곳 |
| 각 기기 설정 | 서비스가 바뀔 때마다 수정 | 최초 1회 "DNS 서버 = dns-01"만 지정 |

#### 클러스터 CoreDNS가 있는데 왜 따로 필요한가

| 누가 조회하나 | 쓰는 DNS | 이유 |
|---|---|---|
| Pod → Pod | 클러스터 CoreDNS | `*.svc.cluster.local`, 클러스터 안에서만 사용 |
| 노드(containerd) → Zot 이미지 받기 | 노드 OS의 DNS 설정 | containerd는 노드에서 동작해 클러스터 CoreDNS를 쓰지 않는다 |
| 사용자 PC → Jenkins, Gitea 등 | PC의 DNS 설정 | 클러스터 CoreDNS는 클러스터 밖에서 닿지 않는다 |

- 그래서 **Pod끼리는 클러스터 CoreDNS, 클러스터 밖(노드, PC)은 dns-01**로 나눈다.

#### 노드가 클러스터 CoreDNS를 쓰면 생기는 문제

클러스터 CoreDNS는 모르는 이름을 **노드의 DNS 설정(`/etc/resolv.conf`)에 적힌 곳으로 넘긴다** (`forward . /etc/resolv.conf`).
dns-01은 `forward`가 없어서, 모르는 이름은 **바로 "없음"으로 답하고 끝낸다**.

| | 클러스터 CoreDNS | dns-01 |
|---|---|---|
| 모르는 이름 | 다른 곳에 넘김 (안내 데스크) | 바로 답함 (본사) |

**문제 ① 전달 루프: 자기 자신에게 계속 떠넘김**

노드의 DNS 설정을 클러스터 CoreDNS로 바꾸면, "모르면 넘길 곳"이 CoreDNS 자신이 된다.

```
CoreDNS: "zot.aim.test? 모른다 → 노드 DNS 설정에 적힌 곳에 묻자" → 자기 자신
CoreDNS: "zot.aim.test? 모른다 → 노드 DNS 설정에 적힌 곳에 묻자" → 자기 자신
... 반복
```

- 예: 안내 데스크가 "모르면 본사에 물어보세요"라고 하는데, 본사 번호가 안내 데스크 자신의 번호인 상황
- CoreDNS의 `loop` 플러그인이 반복을 감지하면 스스로 종료한다 → **클러스터 DNS 전체가 멈추고 모든 Pod의 이름 조회 실패** (`CrashLoopBackOff`)

**문제 ② 순환: 서로가 서로를 기다림**

클러스터 CoreDNS도 Pod이므로, 노드가 이미지를 받아야 뜬다.

```
1. 노드 재부팅 → CoreDNS Pod를 띄워야 함
2. 이미지를 받으려면 "zot.aim.test" 이름 조회 필요
3. 노드는 이름을 클러스터 CoreDNS에게 묻도록 설정됨
4. CoreDNS는 아직 안 떴음 (1번에서 뜨려던 중)
5. 조회 실패 → 이미지 못 받음 → CoreDNS 못 뜸 → 1번으로
```

- 예: 금고 열쇠를 금고 안에 넣고 잠근 상황
- 4절 "분리 이유"의 순환 의존과 같은 구조다. 클러스터를 띄우는 쪽(노드)이 클러스터 안의 것에 의존하면, 한 번 멈췄을 때 스스로 일어나지 못한다.

**둘 다 모르는 이름이면? → dns-01에서 끝난다**

```
# aim.test 안의 없는 이름
Pod → 클러스터 CoreDNS: "nothing.aim.test?" → dns-01에 전달
dns-01: 영역 파일에 없음 → "없음 (NXDOMAIN)"   ← 끝
# aim.test가 아닌 이름
dns-01: "aim.test만 담당" → "거절 (REFUSED)" ← 끝
```

- 예: 안내 데스크가 본사에 물었는데 본사가 "그런 직원 없습니다"라고 하면, 그대로 손님에게 전하고 끝
- `hosts` 플러그인은 없는 이름에 NXDOMAIN이 아니라 SERVFAIL("서버 고장")로 답한다. SERVFAIL을 받은 쪽은 다른 서버에 다시 묻거나 재시도하므로 응답이 늦어지고, 모니터링에서 실제 장애와 구분되지 않는다. 그래서 영역 파일(`file` 플러그인)로 바꿨다 (11절). Kubernetes 설정(`k8s-security`)은 전환·검증 완료, dns-01(`configs/security`)은 아직 `hosts` 사용

**규칙: 전달은 클러스터 안 → 클러스터 밖 한 방향으로만**

| 구성 | 결과 |
|---|---|
| 클러스터 CoreDNS → dns-01 (dns-01은 전달 안 함) | 정상 |
| 노드 DNS 설정 = 클러스터 CoreDNS | 루프 + 순환 |
| 클러스터 CoreDNS → dns-01 → 클러스터 CoreDNS (dns-01에 `forward` 추가) | 루프 |

- dns-01에는 클러스터 쪽으로 넘기는 `forward`를 넣지 않는다.
- 노드와 PC의 DNS 설정은 dns-01을 가리킨다.
- 사용자 접속 시에도 dns-01은 클러스터에 묻지 않고 `*.aim.test → Ingress 입구 IP`로 직접 답한다. 클러스터로 들어가는 것은 DNS 질의가 아니라 PC의 웹 요청(HTTPS)이며, 안쪽 서비스 분배는 Ingress가 맡는다.

#### 장점

| # | 장점 | 쉬운 설명 | hosts 파일 | 현재 상태 |
|---|---|---|---|---|
| 1 | 한 곳에서 관리 | 서비스 주소가 바뀌어도 dns-01 한 줄만 고치면 모든 기기에 반영 | 모든 기기 수정 | 서버 구축 완료, 실제 서비스 레코드 등록 전 |
| 2 | 와일드카드 | `*.aim.test → Ingress 입구 IP` 한 줄로 새 서비스도 바로 접속 | 불가 (이름마다 한 줄) | `file` 플러그인으로 Kubernetes 검증 완료 (`*.apps.aim.test`, 11절). dns-01 미적용 |
| 3 | 이름 유지 | IP가 바뀌어도 매니페스트·파이프라인의 `zot.aim.test`는 그대로 | 모든 기기 수정 | 서버 구축 완료, 실제 서비스 레코드 등록 전 |
| 4 | 접근 제어 | 허용된 대역만 내부 주소 조회 가능 | 없음 | 구축 완료 (7절 acl) |
| 5 | 기록과 문제 추적 | 누가 무엇을 조회했는지 로그·메트릭으로 확인 | 기록 없음 | 구축 완료 (9절) |
| 6 | 빠른 실패 응답 | 폐쇄망에서 인터넷 주소 조회 시 기다리지 않고 즉시 거절 | 없음 (타임아웃까지 대기) | 구축 완료 (외부 도메인 REFUSED) |
| 7 | 이중화 | 한 이름에 IP 여러 개 등록, DNS 서버 자체도 이중화 | 어려움 | STEP 19 예정 |
| 8 | 역방향 조회 | 로그의 IP를 서버 이름으로 확인 (PTR) | 제한적 | `records.txt`에서 PTR 자동 생성, Kubernetes 검증 완료 (11절). dns-01 미적용 (`hosts` 설정은 역방향 영역이 없어 REFUSED) |

#### 자주 헷갈리는 점

- **DNS는 연결을 해 주지 않는다.** 주소만 알려 주고, 접속은 조회한 쪽이 직접 한다.
- **DNS는 인증서를 관리하지 않는다.** 인증서는 서비스나 Ingress에 설치한다.
  인증서는 이름 기준으로 발급되므로, DNS로 이름을 유지하면 IP가 바뀌어도 재발급이 필요 없다.
- **TTL(60초)은 기기가 답을 기억하는 시간이다.** 레코드를 고친 뒤 최대 60초 안에 모든 기기가 새 주소를 쓴다.

#### 사용자 요청 흐름 (`https://jenkins.aim.test`)

```
① PC ──"jenkins.aim.test?"──▶ dns-01 ──"Ingress 입구 IP"──▶ PC     (DNS: 보안 그룹 53, acl, 로그)
② PC ──HTTPS 443──▶ Ingress (인증서 *.aim.test, Host 헤더 확인)
③ Ingress ──▶ jenkins Service ──▶ Jenkins Pod                        (Cilium, NetworkPolicy)
```

| 증상 | 막힌 단계 | 확인할 곳 |
|---|---|---|
| 주소를 찾을 수 없음 | ① | PC DNS 설정, 보안 그룹 53, acl, dns-01 로그 |
| 연결 시간 초과 | ② | 보안 그룹 443, 입구 IP |
| 인증서 경고 | ② | Ingress 인증서, PC의 CA 신뢰 등록 |
| 404 | ③ | Ingress 규칙의 host 이름 |
| 502, 503 | ③ | Pod 상태, NetworkPolicy |

#### 규모에 따른 판단

- 노드 3대, PC 몇 대, 서비스 몇 개 수준에서는 hosts 파일도 현실적인 선택이다.
- 기기·서비스·주소 변경이 늘어날수록, 그리고 와일드카드·접근 제어·기록이 필요할수록 DNS 서버가 유리하다.
- 모든 서비스가 클러스터 안에 있으면 장애 복구 효과(분리 이유)는 작아지고, 주 효과는 클러스터 밖에서 이름으로 찾기(노드의 이미지 받기, PC 접속)가 된다.

## 5. 구축 목표

- [x] CoreDNS 구축
- [x] 테스트용 내부 도메인 등록 및 TCP/UDP 질의 검증
- [x] Podman 및 Kubernetes 호환성 검증
- [x] ACL 기반 DNS 접근 제어 검증
- [ ] 실제 인프라 도메인 연동
- [ ] 추가 보안 설정
- [ ] 이중화 및 모니터링
- [ ] NHN Cloud 확장 검증

## 6. CoreDNS 핵심 개념

| 구성 요소 | 역할 |
|---|---|
| Corefile | DNS 서버의 동작을 정의하는 설정 파일 |
| hosts | 도메인 이름과 IP 주소의 관계를 정의하는 파일 (dns-01 Podman 설정에서 사용) |
| 영역 파일 (zone file) | 한 영역의 레코드를 DNS 표준(RFC 1035) 형식으로 적은 파일 (Kubernetes 설정에서 사용, 11절) |
| records.txt | 사람이 고치는 레코드 목록. 영역 파일은 여기서 자동 생성 |

- Corefile: 어떻게 동작할지 정의
- hosts / 영역 파일: 어떤 IP를 반환할지 정의

### DNS 동작 원리

- DNS는 IP 주소를 생성하거나 할당하지 않는다.
- DNS는 도메인에 대응하는 IP 주소를 반환한다.
- DNS 해석 성공과 실제 서비스 접속 성공은 별개다.

### Corefile 주요 설정

| 설정 | 의미 |
|---|---|
| Zone | DNS가 관리하는 도메인 영역 |
| 53 | DNS 기본 포트(TCP/UDP) |
| TTL | DNS 응답 캐시 유효시간 |
| errors | 오류 로그 기록 |

※ 192.0.2.0/24는 RFC 5737에서 정의한 문서 및 예제용 IP 대역이다.

### DNS 질의 및 포트

- 1053: 기존 DNS와 충돌 방지를 위한 실습용 포트
- A: 도메인 -> IPv4 주소
- AAAA: 도메인 -> IPv6 주소
- PTR: IP 주소 -> 도메인(역방향 조회)
- dig: DNS 질의 및 응답 검증 도구

### DNS 응답 상태

- NOERROR: 정상 처리
- NXDOMAIN: 존재하지 않는 도메인
- SERVFAIL: 질의 처리 실패
- REFUSED: 질의 거부
- Recursion: DNS 서버가 다른 DNS 서버 등을 통해 최종 응답을 찾는 방식

### Kubernetes 호환성 검증

- 동일한 CoreDNS 이미지 및 설정 파일 재사용 (2026-12-11부터 Kubernetes는 영역 파일 방식 Corefile 사용, 11절)
- Podman 및 Kubernetes 기반 배포 성공
- TCP/UDP DNS 응답 동일성 확인
- 외부 도메인 재귀 질의 거부 확인


## 7. DNS 접근 제어 (ACL)

### 구축 목적

- 허용된 클라이언트만 내부 DNS 질의 허용
- 출발지 IP 기반 접근 제어
- Podman 및 Kubernetes 환경에서 동일한 ACL 정책 검증

### ACL 주요 설정

| 설정 | 역할 |
|---|---|
| acl | DNS 질의 접근 제어 |
| allow net | 지정된 IP 또는 네트워크 허용 |
| block net * | 나머지 클라이언트 질의 차단 |
| log | DNS 질의 및 응답 로그 기록 |

### 검증 결과

| 환경 | 허용 UDP | 허용 TCP | 차단 UDP | 차단 TCP |
|---|---|---|---|---|
| Podman | NOERROR | NOERROR | REFUSED | REFUSED |
| Kubernetes | NOERROR | NOERROR | REFUSED | REFUSED |

- 허용 클라이언트: 정상 DNS 응답 반환
- 차단 클라이언트: REFUSED 및 EDE 15(Blocked) 반환
- 기존 Infrastructure DNS 및 Cluster DNS 정상 유지

### 배포 자동화

| 스크립트 | 역할 |
|---|---|
| scripts/deploy-podman-acl.sh | ACL 네트워크 및 컨테이너 구성 |
| scripts/deploy-k8s-acl.sh | Pod IP 조회 및 Kustomize 기반 ACL 배포 |

- 기존 이미지 활용으로 외부 이미지 다운로드 방지
- 기존 환경에서 스크립트 재실행 검증 완료
- 신규 환경에서 스크립트를 통한 최초 자동 배포 검증은 별도 진행 예정

### 운영 시 고려사항

- Kubernetes Pod IP 변경 시 ACL 설정 갱신 필요 → STEP 16에서 acl은 대역, Pod 단위 제어는 NetworkPolicy(라벨)로 분리해 해소 (10절)
- NAT 및 네트워크 구성에 따른 실제 출발지 IP 확인 필요
- ACL은 DNS 질의 접근 제어이며 서비스 자체의 접근 제어와는 별개
- 현재 동일 노드 기반 실습 검증이며 운영 보안 정책은 별도 설계 필요

## 8. DNS 응답 크기 및 접근 제어 검증

- **발견:** 차단한 클라이언트의 `ANY` 질의에 `any` 플러그인이 먼저 응답해, 접근 권한을 검사하는 `acl`까지 요청이 전달되지 않았다.
- **선택 이유:** 내부 서비스에 접속하려면 `git.aim.test`의 IPv4 주소를 알면 된다. 이 주소는 `A` 질의로 요청하면 `hosts` 플러그인이 `192.0.2.10`을 반환한다. `any` 플러그인은 `ANY` 질의에 짧은 안내를 보내는 역할이라 IPv4 주소 조회에는 필요하지 않았다. 따라서 공식 이미지를 다시 빌드하지 않고 설정에서 `any`를 제거했다.
- **검증:** 변경 후 Podman과 Kubernetes에서 허용 클라이언트는 `git.aim.test`의 IP를 정상 조회했고, 차단 클라이언트의 `ANY` 질의는 UDP와 TCP 모두 `REFUSED`(요청 거절)로 처리됐다.

### UDP 응답 크기 제한

- **설정 목적:** 큰 DNS 응답은 전송 중 여러 조각으로 나뉠 수 있다. 조각 하나만 유실돼도 전체 응답을 받지 못할 수 있어 UDP 응답 크기에 상한을 뒀다.
- **선택 이유:** IPv6의 최소 MTU는 1280바이트다. 여기서 IPv6 기본 헤더(40바이트)와 UDP 헤더(8바이트)를 빼면 DNS 메시지를 담을 공간은 1232바이트다. 이를 기준으로 `bufsize 1232`를 적용했다.
- **검증:** `dig +bufsize=4096`으로 조회했을 때 응답에 표시된 상한은 `udp: 1232`였고, `+bufsize=512`로 조회했을 때는 `udp: 512`였다. 두 경우 모두 `git.aim.test`의 A 레코드로 `192.0.2.10`을 받았다.

참고: [CoreDNS bufsize 공식 문서](https://coredns.io/plugins/bufsize/) · [DNS Flag Day 2020 권고](https://www.dnsflagday.net/2020/)

## 9. Prometheus 메트릭

### 구축 목적

- DNS 질의량, 응답 코드, ACL 허용·차단 건수를 수치로 확인
- 이후 Rate Limiting, 부하 테스트, 이중화 검증의 판단 근거로 활용

### 설정

| 위치 | 변경 |
|---|---|
| configs/security/Corefile | `prometheus 0.0.0.0:9153` 추가 |
| k8s-security/deployment.yaml | `metrics` 컨테이너 포트 9153 선언 |
| k8s-security/service.yaml | `metrics` 서비스 포트 9153 추가 |
| k8s-security/podmonitor.yaml | 팀 Prometheus Operator 수집 설정 (별도 적용) |
| scripts/deploy-podman-security.sh | `METRICS_BIND` 지정 시 메트릭 포트 공개 |

- 메트릭 포트는 `acl` 플러그인의 보호 대상이 아니므로 네트워크 계층에서 접근을 제한한다.
- Kubernetes는 ClusterIP로 클러스터 밖에 공개하지 않는다.
- Kubernetes 배포 스크립트는 `configs/security/Corefile`을 기준으로 설정을 생성하므로 메트릭 설정도 함께 반영된다.

### Podman 메트릭 공개

ACL 네트워크(`dns-lab-acl-net`)는 `--internal`이라 호스트 포트를 공개할 수 없다.
ACL 네트워크는 그대로 두고, 메트릭 전용 네트워크를 추가로 연결해 지정한 호스트 주소에만 공개한다.

```bash
# 기본: 메트릭 포트 비공개
bash scripts/deploy-podman-security.sh

# 사설 IP의 9153에만 공개
METRICS_BIND=10.60.0.74 bash scripts/deploy-podman-security.sh
```

| 구분 | 값 |
|---|---|
| 메트릭 전용 네트워크 | `dns-lab-metrics-net` (172.29.54.0/24) |
| 공개 주소 | `METRICS_BIND`로 지정한 호스트 주소의 9153/tcp |
| 접근 허용 | NHN 보안 그룹에서 수집 서버 사설 IP만 `/32`로 허용 |

- DNS 질의 포트(53)는 공개하지 않으며, ACL 판단에 쓰이는 출발지 IP는 변하지 않는다.
- 기존 컨테이너가 있으면 스크립트는 변경하지 않는다. 메트릭 공개 없이 만든 컨테이너는 삭제 후 다시 실행한다.

### 주요 지표

| 지표 | 의미 |
|---|---|
| coredns_dns_requests_total | DNS 질의 수 (proto: udp/tcp) |
| coredns_dns_responses_total | 응답 코드별 응답 수 (rcode: NOERROR, REFUSED 등) |
| coredns_acl_allowed_requests_total | ACL 허용 질의 수 |
| coredns_acl_blocked_requests_total | ACL 차단 질의 수 |

### 검증 결과

NHN Cloud VM(Rocky Linux 9.8)에서 질의 전후 지표 증가량을 비교했다.

| 환경 | 질의 | requests_total | responses_total | ACL 지표 |
|---|---|---|---|---|
| Podman (dns-01) | 허용 6건, 차단 4건 | udp 5, tcp 5 | NOERROR 6, REFUSED 4 | allowed 6, blocked 4 |
| Kubernetes (k8s-01, kind) | 허용 2건, 차단 2건 | udp 2, tcp 2 | NOERROR 2, REFUSED 2 | allowed 2, blocked 2 |

- 허용과 차단이 별도 지표로 분리 집계되며 기존 DNS 응답과 ACL 동작은 유지됐다.
- Kubernetes에서 CoreDNS 로그의 출발지 IP가 클라이언트 Pod IP와 일치해, 단일 노드 kind 기준으로 ACL 판단에 SNAT 영향이 없음을 확인했다.

### 메트릭 접근 범위 검증

보안 그룹에 TCP 9153을 `10.60.0.92/32`(k8s-01)만 허용한 상태에서 확인했다.

| 출발지 | 기대 | 결과 |
|---|---|---|
| k8s-01 (10.60.0.92, 허용) | 수집 가능 | HTTP 200, 지표 조회 성공 |
| cnc-wp-app-01 (10.60.0.80, 미허용) | 차단 | HTTP 000 (타임아웃) |
| dns-01 자신의 127.0.0.1 | 비공개 | 연결 불가 |
| ACL 클라이언트 | 기존 동작 유지 | 허용 NOERROR, 차단 REFUSED, 출발지 IP 변화 없음 |

### 신규 환경 배포 시 발견 사항

저장소 스크립트로 NHN Cloud VM에 처음 배포하며 확인한 내용이다.

| 구분 | 증상 | 조치 |
|---|---|---|
| rootless Podman | `--cpus` 사용 시 `controller cpu is not available` | systemd 사용자 서비스에 cpu 컨트롤러 위임 |
| 이미지 저장소 | rootless(사용자)와 rootful(sudo) 이미지 저장소가 분리 | kind용 이미지를 root 저장소에 별도 확보 |
| kind + Podman | `kind load docker-image`가 이미지를 찾지 못함 | `podman save` 후 `kind load image-archive` 사용 |
| rootless Podman 세션 | 관리자 로그아웃(자동 로그아웃 포함) 시 DNS 컨테이너가 함께 종료 | `loginctl enable-linger`로 사용자 서비스 유지 |

```bash
# cpu 컨트롤러 위임 (재로그인 또는 신규 세션부터 적용)
sudo mkdir -p /etc/systemd/system/user@.service.d
printf '[Service]\nDelegate=cpu cpuset io memory pids\n' | sudo tee /etc/systemd/system/user@.service.d/delegate.conf
sudo systemctl daemon-reload

# 로그아웃 후에도 rootless 컨테이너 유지
sudo loginctl enable-linger rocky
loginctl show-user rocky -p Linger

# kind(Podman) 이미지 적재
sudo podman save -o /tmp/coredns-1.15.0.tar docker.io/coredns/coredns:1.15.0
sudo KIND_EXPERIMENTAL_PROVIDER=podman /usr/local/bin/kind load image-archive /tmp/coredns-1.15.0.tar
```

- `sudo`의 PATH에 `/usr/local/bin`이 없어 kind는 절대 경로로 실행한다.
- 폐쇄망에서는 이미지 아카이브 방식이 기본 배포 절차가 된다.
- linger는 로그아웃 시 종료만 막는다. VM 재부팅 후 자동 시작은 별도 구성이 필요하다.

### 팀 모니터링 연동 (보류)

- 팀 모니터링은 kind 위의 kube-prometheus-stack(Prometheus Operator) 기반이다.
- 현재 팀 모니터링과 DNS가 서로 다른 네트워크에 있어 수집 경로가 없으며, 팀 모니터링의 NHN Cloud 이전 후 연동한다.
- 인프라 DNS는 클러스터와 분리해 dns-01에서 운영하므로, 팀 Prometheus의 정적 수집 대상으로 연동하는 것을 기본안으로 한다.
- DNS 관리 포트를 인터넷에 공개하는 방식은 폐쇄망 목표와 맞지 않아 사용하지 않는다.

연동 당일 절차:

1. 팀 VM 사설 IP 확인
2. NHN 보안 그룹의 TCP 9153 규칙 원격 주소를 팀 VM 사설 IP `/32`로 변경 (k8s-01 테스트 허용 제거)
3. 팀 VM에서 `curl http://10.60.0.74:9153/metrics` 응답 확인
4. 팀 Prometheus `helm/values.yaml`에 수집 대상 추가 후 `helm upgrade`

```yaml
prometheus:
  prometheusSpec:
    additionalScrapeConfigs:
      - job_name: infra-coredns
        scrape_interval: 30s
        static_configs:
          - targets: ['10.60.0.74:9153']
            labels:
              env: lab
```

5. Prometheus Status → Targets에서 `infra-coredns` UP 확인

- CoreDNS를 팀 kind 클러스터 안에 배포하는 경우에는 `k8s-security/podmonitor.yaml`을 적용한다.
- PodMonitor는 Prometheus Operator CRD가 필요하므로 `kustomization.yaml`에 포함하지 않는다.

## 10. Network ACL (STEP 16)

### 배경

VM 재시작 후 Pod IP가 다시 배정되면서, acl에 등록된 허용 Pod IP(`10.244.0.5`)가 CoreDNS 자신의 IP가 되고
허용 클라이언트(`10.244.0.3`)까지 `REFUSED`를 받았다. acl에 개별 Pod IP를 쓰는 방식은 Pod 재생성마다 장애가 된다.

### 역할 분리

| 계층 | 도구 | 기준 | 역할 | 차단 시 결과 |
|---|---|---|---|---|
| 네트워크 계층 (1차) | NetworkPolicy | Pod 라벨 (`access: allow`) | 어떤 Pod가 DNS에 닿을 수 있는지 판단 | 응답 없음 (timeout), CoreDNS 로그·메트릭 기록 없음 |
| DNS 계층 (2차) | CoreDNS `acl` | IP 대역 | 허용 대역 밖(클러스터 Pod 대역 외부) 질의 거절 | `REFUSED` |

| 환경 | acl 허용 대역 | 이유 |
|---|---|---|
| Kubernetes (kind) | 클러스터 Pod 대역 (`--cluster-cidr`, kind 기본 `10.244.0.0/16`) | 클러스터 안의 Pod만 허용 |
| 인프라 DNS (dns-01) | 클러스터 노드 IP 대역 등 | 클러스터 DNS를 거친 질의는 출발지가 노드 IP로 보임 (SNAT) |

Pod가 재생성되어 IP가 바뀌어도 두 계층 모두 설정 변경이 필요 없다.

- acl은 Pod 대역 전체를 허용하므로 Pod 단위 차단은 NetworkPolicy에만 의존한다.
  NetworkPolicy가 빠지면 같은 클러스터의 모든 Pod가 질의할 수 있으므로, 배포 시 `networkpolicy` 존재를 함께 확인한다.

### 근거

| 출처 | 내용 |
|---|---|
| [Kubernetes: Network Policies](https://kubernetes.io/docs/concepts/services-networking/network-policies/) | "ipBlock … should be cluster-external IPs, since Pod IPs are ephemeral and unpredictable." Pod 지정 예시는 모두 라벨 셀렉터 |
| [CoreDNS: acl](https://coredns.io/plugins/acl/) | 출발지 IP/CIDR 기준으로 판단, 예시는 모두 대역 단위. SNAT를 거치면 출발지 IP가 바뀜 |
| [ISC BIND 9 ARM](https://bind9.readthedocs.io/en/latest/reference.html) | `acl our-nets { x.x.x.x/24; x.x.x.x/21; };` + `allow-query { our-nets; };` 로 내부 대역만 질의 허용하는 예시 |
| [AWS Route 53 Resolver inbound endpoint](https://docs.aws.amazon.com/Route53/latest/DeveloperGuide/resolver-forwarding-inbound-queries.html) | DNS 53번 접근을 보안 그룹(네트워크 계층)으로 제어 |

### 설정

| 위치 | 변경 |
|---|---|
| k8s-security/networkpolicy.yaml | `app: infra-coredns`로의 53/UDP·TCP는 `access: allow` Pod만, 9153은 `monitoring` 네임스페이스만 허용 |
| scripts/deploy-k8s-security.sh | acl 허용 대상을 개별 Pod IP 대신 클러스터 Pod 대역으로 생성 (`POD_CIDR`로 지정 가능) |
| scripts/verify-k8s-security.sh | 허용 NOERROR, 차단 timeout 및 CoreDNS 로그 미기록 확인 |

- kind v0.30.0의 kindnet은 NetworkPolicy를 지원한다 (노드에 `inet kindnet-network-policies` nftables 테이블 확인). 별도 CNI 교체는 필요 없다.

### 검증 결과

k8s-01 (kind v0.30.0, kindnet `v20250512`)에서 `scripts/verify-k8s-security.sh`로 확인했다.

| 질의 대상 | 프로토콜 | acl-allow (`access: allow`) | acl-block |
|---|---|---|---|
| Service IP (kube-proxy DNAT 경유) | UDP / TCP | NOERROR / NOERROR | timeout / timeout |
| CoreDNS Pod IP (직접) | UDP / TCP | NOERROR / NOERROR | timeout / timeout |
| CoreDNS 로그 증가 | | +4 | +0 |

- 차단 질의는 `REFUSED`가 아니라 응답 없이 timeout되고 CoreDNS 로그에 기록되지 않아, CoreDNS 도달 전에 차단됨을 확인했다.
- Service IP와 Pod IP 직접 질의 모두 같은 결과로, 우회 경로가 없다.

Pod 재생성 검증 (설정 변경 없이 재실행):

| 시점 | acl-allow | acl-block | 결과 |
|---|---|---|---|
| VM 재시작 후 (변경 전, acl에 Pod IP) | 10.244.0.3 | 10.244.0.6 | 허용 클라이언트도 `REFUSED` |
| 적용 직후 | 10.244.0.3 | 10.244.0.6 | PASS |
| 클라이언트 Pod 삭제·재생성 후 | 10.244.0.11 | 10.244.0.12 | PASS |

- 2026-12-11부터 검증은 Kubernetes(kind)에서만 진행하고 이후 Cilium 환경으로 확장한다. Podman(dns-01)의 네트워크 계층 차단은 보류한다.

### 검증 범위 (설정 확인과 운영 구조 확인)

이 검증은 DNS 서버를 **kind 클러스터 안의 Pod**로 띄운 구조다. 운영에서 인프라 DNS는 **클러스터 밖 dns-01**에 있으므로, 이 결과는 설정(Corefile, acl, NetworkPolicy)이 맞게 동작하는지 확인한 것이다.

| 구분 | 이 검증 (설정 확인) | 운영 구조 (STEP 20에서 확인) |
|---|---|---|
| DNS 서버 | kind 안 infra-coredns Pod | dns-01 (클러스터 밖) |
| 경로 | Pod → Pod (클러스터 내부) | Pod → 노드(SNAT) → dns-01 |
| dns-01에 보이는 출발지 | Pod IP (`10.244.x.x`) | 노드 IP |
| acl 허용 대상 | Pod 대역 | 노드 대역 |
| Pod별 허용/차단 | NetworkPolicy **ingress** (DNS Pod로 들어오는 것) | NetworkPolicy **egress** (Pod가 dns-01로 나가는 것) |
| 추가로 확인할 것 | 없음 | 보안 그룹 53, dns-01 53번 포트(rootless), SNAT |

- 설정을 바꿀 때는 kind 안에서 빠르게 확인하고, 운영 반영 전에 운영 구조로 최종 확인한다.
- Pod 대역 허용 acl은 dns-01에 그대로 옮길 수 없다 (모든 질의가 노드 IP로 보여 REFUSED).

## 11. 영역 파일 전환 (2026-12-11)

### 배경

`hosts` 플러그인으로는 다음이 되지 않았다 (CoreDNS 1.15.0 로컬 실행으로 확인).

| 질의 | `hosts` | 영역 파일 (`file`) |
|---|---|---|
| 없는 이름 (`nothing.aim.test`) | **SERVFAIL** | NXDOMAIN (+SOA) |
| 와일드카드 (`grafana.apps.aim.test`) | 지원 안 함 | NOERROR |
| 역방향 (`10.2.0.192.in-addr.arpa`) | REFUSED (역방향 영역 없음) | NOERROR |

- `hosts`는 목록에 없는 이름을 다음 플러그인으로 넘기고, 받을 플러그인이 없으면 CoreDNS가 SERVFAIL로 답한다.
- 영역 파일은 SOA(영역 정보)를 가지므로 "이 영역에 그런 이름은 없다"(NXDOMAIN)고 답할 수 있다.

### 구성

| 파일 | 역할 |
|---|---|
| k8s-security/records.txt | **사람이 고치는 유일한 파일** (`이름 IP`) |
| scripts/gen-zones.sh | 정방향(`db.aim.test`)과 역방향(`db.192.0.2`) 영역 파일 생성, 바뀐 영역만 serial 증가 |
| k8s-security/db.aim.test, db.192.0.2 | 자동 생성 파일 (직접 수정 금지) |
| k8s-security/Corefile | `aim.test`와 `2.0.192.in-addr.arpa` 두 영역을 한 블록에서 처리 (acl 등 공유) |
| scripts/verify-k8s-zone.sh | records.txt의 모든 레코드에 대해 A와 PTR 일치 확인 |

- CoreDNS는 블록 첫 줄에 적힌 영역의 질의만 받는다. 역방향 질의(`10.2.0.192.in-addr.arpa`)는 `aim.test`가 아닌 별도 영역이라 첫 줄에 함께 적었다.
- 와일드카드는 `*.apps`만 둔다. `*.aim.test`로 두면 없는 이름도 모두 응답해 NXDOMAIN이 사라진다.
- 역방향은 192.0.2.0/24(테스트 대역)만 만든다. 실제 대역이 정해지면 `gen-zones.sh`의 `REV_NET`, `REV_ZONE`과 Corefile을 함께 바꾼다.

### 레코드 추가 절차

```bash
# 1. records.txt에 한 줄 추가 (예: grafana 192.0.2.40)
vi k8s-security/records.txt
# 2. 영역 파일 생성 (정방향·역방향, serial 자동 증가)
bash scripts/gen-zones.sh
# 3. 배포 및 검증
bash scripts/deploy-k8s-security.sh && bash scripts/verify-k8s-zone.sh
```

| 실수 | 막는 장치 |
|---|---|
| records.txt만 고치고 생성을 안 함 | `deploy-k8s-security.sh`가 배포 전 `gen-zones.sh --check`로 중단 |
| 형식이 틀린 줄 | `gen-zones.sh`가 오류로 중단 |
| 정방향과 역방향 불일치 | 한 목록에서 함께 생성 + `verify-k8s-zone.sh`가 A·PTR 질의로 확인 |
| serial 올리기 누락 | `gen-zones.sh`가 내용이 바뀐 영역만 자동 증가 |

### SOA serial

영역 파일의 버전 번호다. SOA 줄 괄호 안의 첫 숫자다.

```
@  IN SOA ns1.aim.test. admin.aim.test. ( 2026121102 7200 3600 1209600 60 )
                                          └─ serial ─┘ YYYYMMDD + 그날의 변경 순번
```

- `file` 플러그인은 1분마다 파일의 serial을 확인해, 메모리의 값과 **다르면** 다시 읽는다 (CoreDNS 1.15.0 `plugin/file/file.go`). 레코드만 고치고 serial을 그대로 두면 예전 답을 계속 준다.
- DNS 표준에서는 **더 큰 값이 새 버전**이다. 보조 DNS 서버(STEP 19)는 serial이 커졌을 때만 영역을 복사해 가므로 serial은 항상 올리기만 한다. `gen-zones.sh`는 `max(오늘01, 기존+1)`을 쓴다.
- kind에서는 파일이 바뀌면 ConfigMap 이름이 바뀌어 Pod가 새로 뜨므로 serial과 무관하게 반영된다. dns-01처럼 컨테이너가 계속 떠 있는 환경과 보조 서버 동기화에서 serial이 필요하다.

### 검증 결과

k8s-01 (kind v0.30.0)에서 `verify-k8s-zone.sh`, `verify-k8s-security.sh`로 확인했다.

| 질의 | 결과 |
|---|---|
| A 4개 (ns1, git, registry, jenkins) | NOERROR, records.txt의 IP |
| PTR 4개 | NOERROR, 각 이름 |
| 와일드카드 (`test.apps`, `a.b.apps`) | NOERROR, 192.0.2.80 |
| `nothing.aim.test` | NXDOMAIN |
| `google.com` | REFUSED |
| 기존 acl + NetworkPolicy | 허용 NOERROR 4건, 차단 timeout 4건, 차단 로그 0건 |

- 배포 직후 기존 Pod가 종료 중일 때 첫 질의가 응답을 못 받는 경우가 있어, `verify-k8s-zone.sh`는 Pod 교체가 끝날 때까지 기다린 뒤 확인한다.
- 범위: Kubernetes 설정(`k8s-security`)만 전환했다. dns-01(`configs/security`)은 STEP 20에서 같은 방식으로 반영한다.

## 참고

- https://coredns.io/
- https://coredns.io/plugins/acl/
- https://coredns.io/plugins/file/
- https://coredns.io/plugins/hosts/
- https://coredns.io/plugins/log/
- https://coredns.io/plugins/metrics/
- https://kubernetes.io/docs/concepts/services-networking/network-policies/
- https://kubernetes.io/docs/tasks/manage-kubernetes-objects/kustomization/

## Roadmap

- [향후 구현 계획 및 진행 현황](./TODO.md)
