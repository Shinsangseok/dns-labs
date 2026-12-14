# Terminal-lab 후속 TODO / 작업 인수인계

[인덱스](README.md) · [기존 dns-labs 로드맵](../../TODO.md)

기준일 2026-12-14. 이 체크리스트는 기존 kind/dns-01 로드맵과 별개이다. 기존 로드맵의 STEP 16+/20/21(영역 파일 전환, 운영 구조 검증, rootless dns-01 자동 시작)을 통째로 완료 처리하지 않는다.

## 1. Terminal-lab 완료 항목

- [x] Registry VM에 CoreDNS Rootful Podman 배포, host network, 자원 제한 및 SELinux 유지.
- [x] aim.test 4개 내부 도메인, 기존 업스트림 외부 Forwarding.
- [x] Kubernetes Cluster DNS 조건부 전달 및 Pod 내부/외부/Service DNS 검증.
- [x] Kubernetes 노드 DNS 사전 테스트, 백업, 실행 중 설정 적용.
- [x] 개인 Zot 한정 CRI-O insecure 예외, reload, 이미지 Pull.
- [x] Jenkins 호스트와 실제 Native Agent DNS 적용, 기존 Agent 상태 유지.
- [x] Jenkins 별도 Job으로 Native Overlay + OCI Build/Push 검증.
- [x] Kubernetes CRI-O Pull 및 동일 manifest digest 비교.
- [x] 양쪽 DNS 영역의 UDP/TCP ACL 허용/차단 8개 테스트.
- [x] RestartPolicy always, 부팅 unit enable, 프로세스 자동 복구 및 Zot PID 유지.
- [x] 복구 후 노드/Agent DNS와 기존 팀 워크로드 상태 확인.
- [x] 공개용 구성, 검증 결과 및 운영 제약 문서화.

## 2. 운영 보완 우선순위

| 우선순위 | 항목 | 완료 기준 |
|---|---|---|
| P0 | 환경/이름 체계 및 팀 정책 검토 | 팀과 Terminal-lab/NHN 구분, 유지할 Registry 주소, 호스트 DNS 변경 권한 결정 |
| P0 | 공유 보안 그룹 분리 또는 승인된 대안 | Registry DNS ingress TCP/UDP 53을 필요한 출발지만 허용하고 허용/차단 원격 검증 |
| P0 | DNS 설정 지속성 | 클라이언트 DNS 설정의 선언형/관리 방식 확정, 유지보수 시간에 VM 재기동 및 Agent 재생성 검증 |
| P1 | 기존 CI/CD 인프라 설정 분리 | 기존 운영 Job을 덮어쓰지 않고 개인 브랜치에서 Registry 주소·환경 변수·인증 처리 검토 |
| P1 | Kubernetes manifest 환경별 분리 | 검증 환경 overlay에서 이미지 참조 및 환경 전환 검증; 팀 소스/배포 변경은 승인 후 |
| P1 | 운영 Registry TLS | 인증서 검증이 되는 HTTPS 사용, 불필요한 insecure 예외 제거 |
| P1 | NHN Private DNS 적용 검토 | VPC 연결, 이름 체계, 네임서버 적용, 서비스별 SLA/제약 확인 |
| P2 | HA / 장애 영역 | 단일 Registry VM 장애 시 내부 DNS까지 중단되는 SPOF 해결 및 전환 검증 |
| P2 | 관측성·Rate Limiting | 기존 팀 모니터링 재사용, 필요한 지표/경보 및 제한된 격리 테스트 |
| P2 | 폐쇄망 재현성 | 외부 Forwarding/팀 외부 Registry 의존 제외한 오프라인 배포 검증 |

누락되지 않도록 P0의 운영 요건은 명시적으로 미완료 상태로 둔다. 현재 실습의 기능 검증 종료와 운영 완료를 구분한다. 실제 VM 재부팅이나 Agent 재생성은 기존 팀 서비스에 영향이 있을 수 있으므로 유지보수 시간을 확보하고 수행한다.

## 3. Claude 또는 후속 작업자 인수인계

- 원본 팀 애플리케이션 소스 및 기존 운영 Jenkins Job은 수정하지 말고 TODO와 현재 인프라 저장소를 비교한다.
- Git 저장소의 설정 템플릿(kind/dns-01)과 실제 Terminal-lab 호스트별 변경을 혼동하지 않는다.
- Terminal-lab의 실제 호스트 주소 및 모든 접속 정보는 공개 문서에서 제거됐다. 작업 시 기존 운영 기록 또는 관리 콘솔에서 확인하고 문서용 IP를 실제 값으로 착각하지 않는다.
- Jenkins Agent의 현재 DNS 파일 수정은 런타임 검증이며 /run 경로에 있으므로 비영구 설정이다. 재생성 정의/구성 반영을 별도 검토한다.
- 테스트 Pipeline은 테스트 OCI 이미지만 생성하였다. 실제 애플리케이션 CI→매니페스트 갱신→CD 배포는 별도 검증이다.
- 공유 보안 그룹을 즉시 변경하지 않는다. 다른 VM 사용 여부와 최소 권한 설계를 확인하고 승인 후 진행한다.
- NHN Cloud 이전은 확정하지 않은 후보 설계이며 이 문서를 근거로 원격 환경을 수정하지 않는다.
- 비밀번호, 토큰, 인증 파일, Secret, 실제 외부 접근 URL을 Git에 기록하지 않는다.

관련 자료: [deployment.md](deployment.md), [integration.md](integration.md), [validation.md](validation.md), [migration-nhn.md](migration-nhn.md).
