# DNS Roadmap & TODO

> **2026-12-14 별도 환경 체크포인트:** CNC WearPoint Terminal-lab의 기능 통합 및 CoreDNS 자동 복구 검증 완료. [Terminal-lab 후속 TODO](./docs/terminal-lab/TODO.md)와 [검증 결과](./docs/terminal-lab/validation.md) 참고. 아래 기존 kind/dns-01 로드맵은 유지하며, Terminal-lab의 PASS를 이 환경의 미완료 항목으로 자동 전환하지 않는다.

## 1. 최종 목표

완전 폐쇄망 온프레미스 환경에서 Infrastructure DNS의
보안성, 관측성, 안정성 및 고가용성을 확보한다.

## 2. 구현 계획

### STEP 15. Prometheus Metrics
- [x] 기존 환경 및 설정 확인
- [x] Prometheus 플러그인 활성화
- [x] DNS 질의 및 응답 메트릭 검증
- [x] ACL 차단 메트릭 검증
- [x] Podman 및 Kubernetes 배포 설정 반영
- [ ] 팀원 모니터링 인프라 연동 (보류: 팀 모니터링 NHN Cloud 이전 후 진행)

### STEP 16. Network ACL
- [x] 독립 테스트 네트워크 구성 확인
- [x] 네트워크 계층 접근 제어 구현 (Kubernetes NetworkPolicy, 라벨 기준)
- [x] 허용 및 차단 정책 검증
- [x] CoreDNS 도달 전 패킷 차단 확인
- [ ] Pod가 aim.test 이름을 쓰는지 확인 (Jenkins 파이프라인, 매니페스트) → 스텁 도메인 필요 여부 결정
  - 2026-12-11 팀 환경 저장소 확인: aim.test 미사용, 도구(Gitea·Jenkins·Zot)는 별도 VM. 배포 매니페스트 저장소는 미확인 → 이름 체계 확정 후 재확인
- [ ] (필요 시) 클러스터 DNS의 aim.test 전달(스텁 도메인) 및 인프라 DNS ACL에 노드 주소 허용

### STEP 16+. 영역 파일 전환 (2026-12-11 추가, README 11절)
- [x] `hosts` → `file` 플러그인 전환 (없는 이름 SERVFAIL → NXDOMAIN)
- [x] 와일드카드(`*.apps.aim.test`), 역방향(PTR) 지원
- [x] `records.txt` 한 곳에서 정방향·역방향 영역 파일 자동 생성, serial 자동 증가
- [x] 생성 누락 시 배포 중단(`gen-zones.sh --check`), A·PTR 일치 검증
- [x] Kubernetes(kind) 검증 (`K8S_ZONE_PASS`, 기존 `K8S_NETWORK_ACL_PASS` 유지)

### STEP 20. 실제 서비스 연동 (2026-12-11 추가)
- [ ] kind Pod → dns-01 운영 구조 검증 (README 10절 "검증 범위")
  - [ ] NHN 보안 그룹: k8s-01 → dns-01 53/UDP·TCP 허용
  - [ ] dns-01 53번 포트 수신 (rootless Podman: `ip_unprivileged_port_start=1024`, sudo 필요)
  - [ ] dns-01 로그의 출발지 IP 확인 (노드 IP 예상, rootless 네트워크 pasta 영향 포함)
  - [ ] dns-01 acl을 노드 대역으로, Pod별 제어는 NetworkPolicy egress로
- [ ] dns-01에 영역 파일 방식 반영 (`configs/security`)
- [ ] 클러스터 Ingress 입구 IP 확인
- [ ] `*.aim.test → Ingress 입구 IP` 등록 (와일드카드 범위는 NXDOMAIN 유지 위해 하위 영역 사용 검토)
- [ ] dns-01 acl에 노드·PC 대역 허용
- [ ] NHN 보안 그룹 53/UDP·TCP를 노드·PC 대역에만 허용
- [ ] 노드 DNS 설정을 dns-01로 지정 (팀 승인 필요: 호스트 DNS 변경)
- [ ] PC DNS 설정 및 접속 검증 (`https://jenkins.aim.test` 등)
- [ ] 노드에서 `zot.aim.test` 이미지 받기 검증

### STEP 21. dns-01 자동 시작 (2026-12-11 추가)
- [ ] 재부팅 후 CoreDNS 컨테이너 자동 시작 구성 (systemd 사용자 서비스 / Quadlet)
  - 2026-12-11 임시 적용: `podman update --restart always`, `systemctl --user enable podman-restart.service` (linger 사용 중)
  - 주의: `podman kill`/`podman stop`은 사용자 중지로 기록되어 재시작 정책이 동작하지 않음. 비정상 종료 확인은 `kill -9 <컨테이너 PID>`로 한다
  - 운영 방식(Quadlet, 바이너리+systemd, NHN Private DNS) 팀 확인 후 확정
- [ ] VM 재부팅 후 질의 응답 검증

### STEP 17. Rate Limiting
- [ ] 구현 방식 선정
- [ ] 과도한 DNS 질의 제한
- [ ] 정상 질의 및 제한 정책 검증

### STEP 18. 장애 대응 검증
- [ ] 격리 환경에서 제한된 부하 테스트
- [ ] 정상 DNS 질의 유지 확인
- [ ] 서비스 장애 및 복구 검증

### STEP 19. 고가용성(HA)
- [ ] 단일 VM 내 인스턴스 이중화 (재검토: VM 장애에는 효과 없고, 두 컨테이너가 같은 호스트 IP:53을 함께 쓸 수 없음)
- [ ] DNS 장애 전환 검증
- [ ] VM 확보 후 VM 단위 이중화
- [ ] 물리 서버 장애 영역 분리 여부 확인

## 2-1. 우선순위 및 공수 (2026-12-11 기준)

실제 효과(노드·PC가 이름으로 서비스를 찾기)가 나는 작업을 먼저 한다.

| 순서 | 작업 | 예상 공수 | 선행 조건 |
|---|---|---|---|
| ~~1~~ | ~~STEP 16+ 영역 파일 전환~~ | 완료 (2026-12-11) | |
| 1 | STEP 20 운영 구조 검증 (kind Pod → dns-01) | 반나절 ~ 1일 | 보안 그룹 53 허용 |
| 2 | STEP 20 실제 서비스 연동 (나머지) | 1일 | Ingress 입구 IP, 노드 DNS 변경 팀 승인, 이름 체계 확정 |
| - | STEP 16-05 스텁 도메인 필요 여부 확인 | 1 ~ 2시간 | 이름 체계 확정 (현재 Pod의 aim.test 사용 없음) |
| 3 | STEP 21 dns-01 자동 시작 | 2 ~ 3시간 | 없음 |
| 4 | STEP 19 HA | 1 ~ 1.5일 | dns-02 VM |
| 5 | STEP 17 Rate Limiting | 0.5 ~ 1일 | 내부망 소규모로 범위 축소 검토 |
| 5 | STEP 18 장애 대응 검증 | 0.5 ~ 1일 | 범위 축소 검토 |
| 6 | Cilium 환경 재검증 | 0.5일 | Cilium 클러스터 |
| - | STEP 15-06 팀 모니터링 연동 | 2 ~ 3시간 | NHN Cloud 이전 |
| - | 공통 완료 조건, 문서 정리 | 0.5일 | |

| 범위 | 합계 |
|---|---|
| 최소안 (1, 2, 3 + 문서) | 약 2 ~ 3일 |
| 권장안 (최소안 + 4 HA + 6 Cilium) | 약 4 ~ 5일 |
| 전체 | 약 6 ~ 8일 |

- 1인 순수 작업 시간 기준. VM 접속, 팀 승인 대기, 예상 못 한 오류는 제외
- 근거: STEP 16-01 ~ 16-04 (설계 논의·문서 포함) 약 반나절
- STEP 20, 21, 19는 dns-01(Podman) 운영 작업이다. Podman 보안 검증(nftables) 보류와의 관계는 확인 필요

## 3. 공통 완료 조건

- [ ] 기존 DNS 기능 및 ACL 정책 유지
- [ ] 자동 배포 스크립트 반영 및 검증
- [ ] Kubernetes YAML 반영 및 검증
- [ ] 폐쇄망 배포 재현성 검증
- [ ] 검증 결과 문서화
- [ ] GitHub Commit 및 Push

## 4. 작업 원칙

- 완전 폐쇄망 온프레미스 우선
- Kubernetes 표준 및 클라우드 이식성 유지
- 기존 서비스 및 소스코드 보존
- 호스트 DNS 및 방화벽 임의 변경 금지
- 독립된 테스트 네트워크 활용
- Prometheus/Grafana 중복 구축 금지
- VM 한 대에서 우선 검증
- VM 및 네트워크 정책 확정 후 HA 확장
- 불필요한 기술 도입 및 최적화 금지
- 단계별 출력 확인 후 다음 단계 진행

## 5. 현재 체크포인트

- 현재 단계: STEP 20 (운영 구조 검증 준비)
- 진행 상태: STEP 16-01 ~ 16-04, STEP 16+ 영역 파일 전환 Kubernetes(kind) 검증 완료
- 다음 작업: 보안 그룹 53 허용 확인 → kind Pod → dns-01 질의, 출발지 IP 확인 (2-1 우선순위 1번)
- 참고: kind 안 검증은 설정 확인용이다. DNS 서버가 클러스터 안 Pod인 구조라 운영 구조(dns-01)와 다르다 (README 10절 "검증 범위")
- 검증 범위: 2026-12-11부터 Kubernetes(kind)에서만 진행, 이후 Cilium 환경으로 확장. Podman 검증은 보류
- 완료 판정: STEP 16-01 완료 (dns-01 Podman 5.8.2/netavark, 컨테이너 netns nft 사용 가능 / k8s-01 kind v0.30.0, kindnet NetworkPolicy 테이블 확인)
- 보류: STEP 15-06 팀 모니터링 연동 (NHN Cloud 이전 대기, README 9절 연동 당일 절차)

## 6. 미확정 사항

- 운영 VM 수 및 물리 서버 배치
- ~~Network ACL 구현 방식~~ → acl은 대역, Pod 단위 제어는 NetworkPolicy(라벨)로 결정 (README 10절)
  - kind v0.30.0 kindnet은 NetworkPolicy 지원 확인, CNI 교체 불필요
- Rate Limiting 구현 방식
- VM 재부팅 후 DNS 컨테이너 자동 시작 방식 (systemd 등록 등)
  - 2026-12-11 VM 중지 후 기동 시 dns-01 컨테이너, k8s-01 kind 노드 모두 수동 시작 필요 확인
- HA 장애 전환 방식
- Cilium 환경 이전 시 NetworkPolicy 동작 재검증 (표준 NetworkPolicy 지원, CiliumNetworkPolicy 사용 여부)
- 팀 확인 필요 (2026-12-11)
  - 이름 체계: `aim.test` 또는 팀 환경의 기존 도메인 (그 도메인을 어디서 관리하는지: NHN DNS Plus 등 공개 DNS / 도메인 업체)
  - 인프라 DNS 운영 방식: dns-01 VM(Podman/Quadlet, 바이너리+systemd) 또는 NHN Cloud Private DNS
  - 도구(Gitea·Jenkins·Zot)를 Cilium 클러스터로 옮기는 범위와 시기 → 레코드가 VM IP에서 Ingress IP로 바뀜
  - 노드 DNS를 dns-01로 지정 (호스트 DNS 변경)

환경 확인 및 팀 정책 확정 후 결정한다.
