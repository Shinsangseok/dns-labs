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
- [ ] 실제 인프라 도메인 연동
- [ ] 접근 제어 및 보안 설정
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

## 참고

- https://coredns.io/
