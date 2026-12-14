# NHN Cloud 이전 방향 (설계 후보, 미적용)

[인덱스](README.md) · [후속 TODO](TODO.md)

Terminal-lab과 NHN Cloud는 별개 환경이다. Terminal-lab에서 검증한 인프라의 역할 구분을 유지하되 클라우드에서는 관리형 서비스를 우선 검토한다. 기존 사설 IP, SSH 주소, HTTP Registry 예외를 그대로 이식하지 않는다.

| 계층 | Terminal-lab | NHN Cloud 이전 후보 |
|---|---|---|
| Infra DNS | Registry VM의 CoreDNS | NHN Private DNS |
| Cluster DNS | Kubernetes CoreDNS | NKS 또는 자체 Kubernetes의 Cluster DNS |
| 이미지 저장소 | Zot (개인 HTTP 테스트) | Zot HTTPS 운영 또는 NHN Container Registry(NCR) |
| Git / CI | Gitea, Jenkins | 요구사항에 맞춰 유지/이전 |
| DNS 안정성 | 단일 VM + 프로세스 자동 재시작 | 관리형 Private DNS 가용성 조건 확인 |
| 보안 | 공유 보안 그룹, DNS ACL | VPC 경계, 서비스별 최소 권한, 인증·TLS, 필요 시 정책 고도화 |

## 적용 순서 (실행 전 팀 승인)

1. 대상 VPC, 서브넷, 서비스 배치, 클러스터 DNS 및 실제 팀 DNS 이름 체계를 확인한다.
2. NHN Private DNS Zone을 만들고 VPC에 연결한다. 실제 VM / 서비스 주소를 A/CNAME 등 적합한 레코드로 등록한다. Zone 이름은 공식 가이드와 팀의 도메인 정책에 맞는 이름으로 정한다. 사용했던 aim.test 예제를 운영 도메인으로 고정하지 않는다.
3. NHN이 제공하는 Private DNS 포트 IP를 인스턴스 리졸버로 지정하고 OS와 컨테이너에서 해석 동작을 검증한다. VPC 설정 변경에 따른 포트 IP 변경과 다중 VPC 인터페이스 제약도 고려한다.
4. Kubernetes Cluster DNS는 Service DNS 역할을 유지하고 사설 이름의 해석 경로를 대상 환경에서 검증한다. 기존 CoreDNS 조건부 전달 필요 여부는 NKS/클러스터 운영 설정을 확인한 뒤 결정한다.
5. Registry를 선택한다. NCR을 이용하는 경우 제공 URI/Private URI 및 인증 방식을 확인하고, OCI 호환 CI에서 이미지 Push/Pull 검증 후 실제 배포 정책을 확정한다. Zot을 유지하는 경우 HTTPS와 인증서 검증 정책을 적용한다.
6. DNS·Registry 연결 경로 및 방화벽 정책을 확인한다. 팀 Jenkinsfile과 배포 매니페스트는 검증용 환경 설정과 운영 설정을 분리한다.
7. 테스트 이미지와 동일 digest 비교, 팀 CI/CD·서비스 기능 및 장애 복구 검증 후 승인된 범위만 전환한다.

## 고가용성 판단

NHN Private DNS는 사용자 DNS 전용 VM이나 Pod 설치 없이 VPC에 DNS를 제공하는 관리형 서비스다. 논리적 DNS 포트 IP 개수가 내부 물리 DNS 서버 수를 뜻하는 것은 아니다.

현재 확인 가능한 공식 가이드에서는 Private DNS의 구체적인 내부 이중화 구조(AZ 분산 등)나 별도 가용성 보장 수치를 확인하지 못했다. 요구 SLA가 엄격하면 기술지원에 서비스별 SLA, AZ 장애 시 동작, 장애 대응 및 리전 범위를 확인한 뒤 확정한다. 관리형 서비스라는 이유로 99.99% 또는 HA를 보장한다고 가정하지 않는다.

DNS가 가용하더라도 단일 Jenkins, Registry, DB 또는 애플리케이션 서버의 가용성까지 보장되지는 않는다.

## 공식 참고 문서

- [NHN Private DNS 콘솔 가이드](https://docs.nhncloud.com/ko/Network/Private%20DNS/ko/console-guide/)
- [NHN Container Registry 개요](https://docs.nhncloud.com/ko/Container/NCR/ko/overview/)
- [NHN Cloud SLA](https://www.nhncloud.com/kr/terms/terms-sla?lang=ko)
