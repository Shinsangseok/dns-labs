# DNS Roadmap & TODO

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
- [ ] 클러스터 DNS의 aim.test 전달(스텁 도메인) 및 인프라 DNS ACL에 노드 주소 허용

### STEP 17. Rate Limiting
- [ ] 구현 방식 선정
- [ ] 과도한 DNS 질의 제한
- [ ] 정상 질의 및 제한 정책 검증

### STEP 18. 장애 대응 검증
- [ ] 격리 환경에서 제한된 부하 테스트
- [ ] 정상 DNS 질의 유지 확인
- [ ] 서비스 장애 및 복구 검증

### STEP 19. 고가용성(HA)
- [ ] 단일 VM 내 인스턴스 이중화
- [ ] DNS 장애 전환 검증
- [ ] VM 확보 후 VM 단위 이중화
- [ ] 물리 서버 장애 영역 분리 여부 확인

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

- 현재 단계: STEP 16-05
- 진행 상태: STEP 16-01 ~ 16-04 Kubernetes(kind) 검증 완료 (Pod 재생성 후에도 PASS)
- 다음 작업: 클러스터 DNS의 aim.test 전달(스텁 도메인) 및 infra-coredns NetworkPolicy·acl 반영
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

환경 확인 및 팀 정책 확정 후 결정한다.
