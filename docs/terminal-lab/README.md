# CNC WearPoint — Terminal-lab Infrastructure DNS

**검증 기간:** 2026-12-13 ~ 2026-12-14 (KST)  
**결론:** Terminal-lab 기능 통합 및 CoreDNS 프로세스 장애 복구 검증 완료. 운영 보안·재부팅 지속성·HA는 미완료.

이 문서는 기존 `dns-labs`의 kind / dns-01 실습(기준 커밋 `1dc9165`)을 변경하거나 대체하지 않는다. 별도의 Terminal-lab 환경에서 CNC WearPoint 인프라의 실제 연동을 검증한 기록이다. NHN Cloud 환경에도 작업을 적용했다는 의미가 아니다.

공개 저장소 기록용으로 실제 사설 IP, 외부 접속 URL·포트, 업스트림 주소 및 사용자 경로를 일반화했다. 예시 주소는 RFC 5737 문서용 `192.0.2.0/24`이며 실제 설정에 그대로 적용하면 안 된다. 비밀번호, 토큰, 인증 키, Secret 값, 원본 로그는 포함하지 않는다.

## 1. 목표와 설계 판단

- Kubernetes 클러스터에서 분리된 Infrastructure DNS로 Git·Registry·Jenkins·노드 이름을 해석한다.
- DNS는 서비스를 연결하거나 IP를 할당하는 것이 아니라 이름을 IP로 해석한다. TCP 연결, 인증, 레지스트리 전송은 별도로 검증한다.
- Kubernetes 내부 서비스 이름은 기존 Cluster DNS가 처리하고, 인프라 영역 `aim.test`만 외부 Infra CoreDNS로 조건부 전달한다.
- 노드 및 런타임은 클러스터 DNS의 기동을 기다리지 않고 Infra DNS로 이미지 저장소를 찾을 수 있다.
- 현재 Terminal-lab은 외부 DNS Forwarding과 기존 외부 Registry를 사용한다. 완전 폐쇄망 재현성까지 검증한 상태는 아니다.
- 기존 팀 서비스 및 소스코드를 유지하며, 소형 OCI 이미지로 통합 테스트한다.

## 2. 토폴로지

| 역할 | 도메인 (검증용) | 문서용 IP | 구성 |
|---|---|---|---|
| Registry / Infra DNS | registry.aim.test | 192.0.2.10 | Zot + CoreDNS, Rootful Podman |
| Jenkins | jenkins.aim.test | 192.0.2.11 | Jenkins Controller + Buildah Agent |
| Git | ci.aim.test | 192.0.2.12 | 독립 Gitea VM |
| Kubernetes | k8s-control.aim.test | 192.0.2.13 | Kubernetes + CRI-O |

```mermaid
flowchart LR
    J["Jenkins / Buildah Agent"]
    N["Kubernetes Node / CRI-O"]
    P["Application Pods"]
    C["Kubernetes Cluster DNS"]
    I["Infra CoreDNS (Registry VM)"]
    Z["Zot Registry"]
    U["기존 외부 DNS"]
    G["Gitea VM"]
    J -->|"DNS query"| I
    N -->|"DNS query"| I
    P -->|"Service DNS"| C
    C -->|"aim.test 조건부 전달"| I
    I -->|"외부 도메인 Forwarding"| U
    I -. "이름 해석 대상" .-> G
    J -->|"OCI push (검증)"| Z
    N -->|"OCI pull (검증)"| Z
```

DNS 질의 흐름과 OCI 이미지 전송 흐름을 구분한다. DNS는 Push/Pull 트래픽을 중계하지 않는다. Gitea는 독립 VM이며 해당 VM의 OS DNS 변경이나 Git Checkout 테스트는 이번 범위에서 수행하지 않았다.

## 3. 버전 및 배치

| 구성 | 검증 당시 |
|---|---|
| CoreDNS | 1.15.0; Registry VM에서 host network |
| Podman (Registry) | 5.8.5 |
| CoreDNS 자원 설정 | CPU 0.5, 메모리 128 MiB |
| Kubernetes / CRI-O | 1.33.13 / 1.33.13, Rocky Linux 9.7 |
| CNI | Cilium, Hubble 설치 환경; 새 NetworkPolicy 검증은 범위 밖 |
| Jenkins / Buildah | Jenkins 2.580.3-lts-slim, Buildah 1.39.3 |
| Buildah 저장소 | overlay, Native Overlay Diff = true |
| 보안 | SELinux Enforcing 유지, CoreDNS 출발지 IP ACL |

## 4. 결과와 읽는 순서

- [deployment.md](deployment.md): Infra CoreDNS, ACL, Forwarding, 배포/재시작 구성
- [integration.md](integration.md): Kubernetes·CRI-O·Jenkins 연동과 롤백 기준
- [validation.md](validation.md): 단계별 근거, Digest, 장애 복구 및 검증 범위
- [migration-nhn.md](migration-nhn.md): NHN Cloud 이전 시 분리 적용할 항목
- [TODO.md](TODO.md): 운영 미완료 사항과 후속 작업 (Claude 인수인계용)

기존 팀 애플리케이션 5종의 Pod는 종료 시점까지 Running/Ready, 재시작 0회를 유지했다. 기존 앱 소스 및 운영용 CI Job을 변경하지 않았다. 별도 테스트 Jenkins Job으로만 검증했으며 실제 앱 이미지의 자동 CD 배포까지 검증하지 않았다.
