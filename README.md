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

- [ ] CoreDNS 구축
- [ ] 내부 도메인 등록
- [ ] 접근 제어 및 보안 설정
- [ ] 이중화 및 모니터링
- [ ] NHN Cloud 확장 검증

## 참고

- https://coredns.io/
