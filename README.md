# DNS Labs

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
| hosts | 도메인 이름과 IP 주소의 관계를 정의하는 파일 |

- Corefile: 어떻게 동작할지 정의
- hosts: 어떤 IP를 반환할지 정의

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

- 동일한 CoreDNS 이미지 및 설정 파일 재사용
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

- Kubernetes Pod IP 변경 시 ACL 설정 갱신 필요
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

## 참고

- https://coredns.io/
- https://coredns.io/plugins/acl/
- https://coredns.io/plugins/hosts/
- https://coredns.io/plugins/log/
- https://kubernetes.io/docs/tasks/manage-kubernetes-objects/kustomization/

## Roadmap

- [향후 구현 계획 및 진행 현황](./TODO.md)
