# 검증 기록 — 2026-12-13 ~ 2026-12-14

[인덱스](README.md) · [후속 TODO](TODO.md)

실제 Terminal-lab 터미널 출력과 Jenkins Console Output에 근거한 결과를 요약하였다. 실제 호스트/공인 URL, 접근 포트, 사설 IP는 공개용으로 제거했다. 아래의 PASS는 개별 검증 범위에 한하며 생산 환경 SLA, 앱 가용성 또는 모든 보안 요구 충족을 뜻하지 않는다.

## 1. 구간별 체크포인트

| 단계 | 검사 | 결과 및 제한 |
|---|---|---|
| 사전 검증 | Infra CoreDNS 내부 4개 도메인, 외부 DNS, 팀 Registry | PASS |
| Cluster DNS | staging 테스트 Pod의 내부·외부 및 Service DNS | PASS; 조건부 Forwarding 적용 |
| STEP14_A | 노드 임시 mount namespace에서 resolver 교체 | PASS; 원본 유지 |
| STEP14_B_01~03 | DNS 백업 SHA256, 관리 상태 조회, 노드 resolver 적용 | PASS; 재부팅 검증 아님 |
| STEP14_B_04~05 | 팀 워크로드·API /readyz·Registry HTTP 응답·CRI-O reload | PASS; PID 동일 |
| STEP14_B_06 | 개인 Zot 테스트 이미지 Pull | PASS; 이미지 참조 및 로컬 보유 확인 |
| STEP15_A~C | 실제 Native Agent 위치 및 DNS, Jenkins 호스트 DNS | PASS; 기존 Agent 유지, 런타임 파일만 수정 |
| STEP15_D | Jenkins 별도 Pipeline: DNS / Native Overlay / OCI Build / Push | SUCCESS |
| STEP15_E | Jenkins가 Push한 이미지와 CRI-O repoDigests 비교 | MATCH |
| STEP16_A~B | 두 DNS 영역의 ACL 구성 및 허용/차단 질의 | PASS; 보안 그룹 제한은 미적용 |
| STEP17_A~C | RestartPolicy always, podman-restart.service enabled | PASS; VM 재부팅 미실시 |
| STEP17_D | 프로세스 종료 후 자동 재실행, Zot PID 유지 | PASS |
| STEP18 | 복구 후 Kubernetes 노드 및 Jenkins Agent DNS 재검증 | PASS; 기존 팀 서비스 Pod 상태 확인 |

## 2. Jenkins 실제 Pipeline 근거

검증 Job: Infra-DNS-Smoke, build #1.
출력 핵심:

```text
Running on buildah-agent-native
buildah version 1.39.3
STORAGE_DRIVER=overlay
NATIVE_OVERLAY_DIFF=true
===== STEP15_D_JENKINS_PIPELINE_PASS =====
Finished: SUCCESS
```

Builder는 외부 베이스 이미지 없이 scratch에서 파일 하나를 복사하여 OCI 이미지를 생성했다. 새 이미지 태그: `lab/dns-smoke:jenkins-20261213110203-1`.

### End-to-End Digest 비교

| 지점 | manifest digest |
|---|---|
| Buildah push --digestfile | sha256:a6b155bf064c7199965a2537e9330b92374df097d6083591d5084273cff88149 |
| CRI-O inspecti status.repoDigests | sha256:a6b155bf064c7199965a2537e9330b92374df097d6083591d5084273cff88149 |

```text
DIGEST_MATCH_PASS
===== STEP15_E_END_TO_END_PASS =====
```

crictl 출력은 "Image is up to date"였다. 동일한 이미지 참조와 로컬 이미지 보유 및 manifest digest 일치를 확인했지만 모든 레이어가 새로 전송되었다거나 전송량을 측정했다고 주장하지 않는다.

## 3. ACL 테스트 — 허용 / 차단 8개

Registry VM에서 dig가 설치되지 않아 패키지를 추가하는 대신 Python 표준 라이브러리로 DNS A 질의를 생성했다. UDP 및 TCP의 출발지 IP를 127.0.0.1(허용)과 127.0.0.2(미허용)로 각각 바인딩하여 같은 DNS 서버로 전송하였다.

| 영역 | 프로토콜 | 허용 127.0.0.1 | 미허용 127.0.0.2 |
|---|---|---|---|
| registry.aim.test | UDP | NOERROR | REFUSED |
| github.com | UDP | NOERROR | REFUSED |
| registry.aim.test | TCP | NOERROR | REFUSED |
| github.com | TCP | NOERROR | REFUSED |

```text
===== STEP16_B_ACL_TEST_PASS =====
```

Python 테스트의 DNS transaction ID 일치와 예상 RCODE(0 또는 5)를 확인했다. 이 검증은 CoreDNS ACL 차단을 확인한다. 네트워크에서 미허용 트래픽의 도달을 방화벽이 차단한다는 의미가 아니며 외부 부하/DDoS 테스트도 수행하지 않았다.

## 4. 자동 재시작 및 복구

```text
RestartPolicy: no -> always
podman-restart.service: disabled -> enabled
BEFORE_RESTART_COUNT=0
SECOND=1 STATUS=running [새 PID] RESTART_COUNT=1
===== STEP17_D_AUTO_RECOVERY_PASS =====
```

호스트에서 CoreDNS 대상 PID에 SIGTERM을 보내 프로세스 장애를 모의했다. 재시작 후 CoreDNS PID가 바뀌었고 Zot PID는 동일했다. 1초 후 폴링에서 Running으로 확인했다. 전체 DNS 중단 시간을 측정한 것은 아니다.

종료 시점 확인:
- Kubernetes 노드 Ready.
- Backend, Frontend, Model Serving, MLflow, MySQL 각각 Running / 1개 Ready / 재시작 0회.
- 모델 등록 작업은 Completed (정상 종료된 일회성 작업).
- Jenkins Controller 및 두 Buildah Agent는 기존 가동 상태를 유지.
- 복구 후 노드에서 registry.aim.test / jenkins.aim.test / github.com 해석 성공, Native Agent에서 registry.aim.test / github.com 해석 성공.

## 5. 완료 판정과 남은 제한

**Terminal-lab 기능 통합 및 단일 CoreDNS 프로세스 장애 복구 검증 완료.** 다음은 완료 범위 밖이거나 미완료다.

- 공유 보안 그룹의 TCP/UDP 53 최소 권한 분리(현재 전체 허용, CoreDNS ACL만 적용).
- Registry/Kubernetes/Jenkins VM 실제 재부팅 후 구성과 DNS 응답 지속성.
- Jenkins Agent의 재시작/재생성에 대한 선언형 DNS 적용 및 지속성 검증.
- DNS 전용 VM의 장애 도메인 분리와 HA 전환.
- Pod별 Cilium NetworkPolicy, 부하/Rate Limiting 및 팀 Prometheus 수집 연동.
- 완전 폐쇄망 오프라인 재현성, 실제 운영용 Job 및 application CD 배포.
- NHN Cloud 이전/검증.

이 제한 사항은 [TODO.md](TODO.md)에 기록한다. 단일 프로세스 복구 성공은 서버 수준 또는 AZ 수준 고가용성 보장이 아니다.
