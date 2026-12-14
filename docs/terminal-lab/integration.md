# Jenkins · Zot · Kubernetes 연동

[인덱스](README.md) · [배치 설정](deployment.md) · [검증 결과](validation.md)

## 1. Kubernetes DNS의 역할 분리

Kubernetes 1.33.13 / CRI-O 1.33.13 환경에서 기존 kube-system CoreDNS ConfigMap을 백업한 다음, 내부 영역만 Infra CoreDNS에 전달하도록 설정했다.

```corefile
aim.test:53 {
    errors
    forward . 192.0.2.10
    cache 30
}
```

위 주소는 문서용 IP이다. 기존 `forward . /etc/resolv.conf`는 유지했고, Kubernetes CoreDNS의 `dnsPolicy: Default`도 유지했다. 실제 클러스터의 일반 서비스 이름을 기존 Cluster DNS가 처리하도록 분리를 유지했다.

staging 테스트 Pod에서 내부 도메인 4개, 외부 DNS, 기존 팀 Registry와 Kubernetes 내부 서비스 DNS 해석을 검증했다. 이 Pod의 수명은 제한된 테스트 목적이며 상시 서비스가 아니다. 조건부 전달 후 별도의 신규 Cilium 정책이나 NetworkPolicy를 작성하여 검증하지는 않았다.

## 2. Kubernetes 노드 DNS

노드의 CRI-O 이미지 Pull은 OS에서 해석 가능한 Registry 이름이 필요하다. 먼저 별도의 mount namespace에서 임시 resolv.conf를 bind mount하여 실제 호스트 파일은 변경하지 않은 상태에서 검증했다.

확인 사항:
- cloud-init 24.4, OpenStack datasource, status done.
- NetworkManager `dns=none`; systemd-resolved inactive.
- /etc/resolv.conf는 cloud-init이 생성한 root:root 일반 파일(644).
- resolv.conf 모듈 semaphore는 발견하지 못함.
- 기존 설정 원본과 메타데이터를 백업하고 SHA256 일치 확인.

원본 백업 후 실행 중 노드의 resolv.conf에 Infra DNS를 첫 번째로 등록하고 기존 외부 resolver 두 개를 예비로 유지했다. 예시:

```text
nameserver 192.0.2.10
nameserver 192.0.2.53
nameserver 192.0.2.54
```

예비 resolver는 외부 도메인 해석에 대한 제한적인 장애 대비다. 내부 `aim.test` 영역의 이중화가 아니며 Infra DNS 실패 시 외부 resolver가 내부 이름 질의를 받을 수 있다. 재부팅 시 cloud-init이 설정을 다시 생성할 가능성은 미검증이다. 실제 VM 재기동이나 cloud-init clean/재실행은 하지 않았다.

## 3. CRI-O 및 개인 HTTP Zot

기존 팀 Registry와 Docker Hub의 설정을 보존하고, 개인 테스트용 HTTP Zot에만 예외를 추가했다.

파일: `/etc/containers/registries.conf.d/90-wearpoint-zot.conf`

```toml
[[registry]]
location = "registry.aim.test:5000"
insecure = true
```

기존 drop-in의 `unqualified-search-registries = ["docker.io"]`는 수정하지 않았다. `systemctl reload crio` 실행 후 활성 상태, 동일 PID, CRI API 연결을 확인했다. 이후 `crictl pull`로 테스트 이미지를 검증했다.

`insecure = true`는 HTTP와 신뢰되지 않은 TLS 인증서를 허용하는 보안 예외다. lab의 테스트용 레지스트리에만 한정하며 운영 환경에는 HTTPS와 정상적인 인증서 검증을 적용한다.

롤백은 이 신규 설정 파일만 제거하고 CRI-O를 reload하는 방식이다. 기존 설정 파일과 팀 Registry 정책은 건드리지 않는다.

## 4. Jenkins 호스트와 실제 Buildah Agent

Gitea와 Jenkins는 독립 VM이다. 실제 Agent 위치를 컨테이너 목록으로 확인한 뒤 Jenkins VM에서만 변경했다.

- Rootful Podman에 Controller, 기존 Agent, `buildah-agent-native`가 실행 중.
- Jenkins 호스트 resolv.conf: 백업 후 Infra DNS 우선 및 기존 외부 resolver 유지.
- 실제 Native Agent: bridge network 유지. 실행 중 생성된 컨테이너 전용 resolv.conf 경로를 inspect로 확인하고 백업한 뒤 해당 파일에 DNS를 적용.
- Controller 및 다른 Agent의 DNS 파일과 inode가 공유되지 않는지 확인. Controller/다른 Agent의 파일은 변경하지 않았다.
- Native Agent 재생성이나 재시작 없이 내부·외부 도메인 해석 성공.
- Agent DNS 파일은 `/run/containers/storage/...` 하위의 Podman 관리 런타임 파일이다. 운영 영구 설정 방식이 아니다. 지속성은 컨테이너 생성 정의에서 --dns 또는 검증된 대체 설정을 적용하고 유지보수 시간에 검증해야 한다.

## 5. 실제 Jenkins 테스트 Pipeline

새 Job `Infra-DNS-Smoke`를 생성하고 실제 `buildah-agent-native`에서 실행했다. 기존 운영용 Job, Jenkinsfile, 팀 이미지 5종 및 애플리케이션 소스는 변경하지 않았다.

단계:
1. Agent의 resolv.conf 및 내부/외부 DNS 확인.
2. Buildah 1.39.3, GraphDriverName=overlay, Native Overlay Diff=true 확인.
3. scratch 기반으로 텍스트 파일 하나를 담은 OCI 이미지 생성 (외부 베이스 이미지 다운로드 없음).
4. 개인 Zot의 lab/dns-smoke 저장소에 고유 태그로 Push. --digestfile로 전송된 manifest digest 기록.
5. 실제 Kubernetes 노드에서 같은 태그를 Pull하고 CRI-O의 repoDigests 값과 비교.

빌드 및 전송 핵심 명령 예시:

```bash
buildah bud --format oci -t "$IMAGE" "$DIR"
buildah push --tls-verify=false --digestfile "$DIR/digest" "$IMAGE" "docker://$IMAGE"
```

`$IMAGE`는 이 실습의 개인 Registry 테스트용 이미지 참조이며 기존 팀 Registry 이미지를 덮어쓰지 않는다. --tls-verify=false는 해당 테스트 목적의 HTTP 예외다.

테스트 이미지는 실행할 프로그램이 없는 scratch 이미지이므로 실제 서비스 Pod 배포 또는 앱 기능 검증용 이미지가 아니다. 통합 검증 대상은 이름 해석, OCI Build/Push/Pull, 동일 manifest digest 및 기존 워크로드 상태다.

## 6. 변경 및 롤백 기준

| 변경 대상 | 롤백 및 주의점 |
|---|---|
| kube-system CoreDNS ConfigMap | 변경 전 백업으로 복원 후 상태 확인 (기존 설정과 버전 확인) |
| 노드 및 Jenkins 호스트 resolver | 각각의 원본 resolv.conf 백업을 복원 |
| Native Agent resolver | 정확한 현재 컨테이너 DNS 파일인지 확인 후 해당 백업을 복원 |
| CRI-O drop-in | 위 신규 파일만 제거하고 reload |
| CoreDNS restart policy | 변경 전 no로 복원; 부팅 unit은 공유 영향 별도 확인 |

복구 명령 실행 전 대상 서버와 백업 경로가 정확한지 확인한다. 이 문서에는 실제 백업 경로·사설 IP가 포함되어 있지 않으므로 그대로 복사하여 운영에 실행하지 않는다.

## 참고

- [Kubernetes: DNS 사용자 지정](https://kubernetes.io/docs/tasks/administer-cluster/dns-custom-nameservers/)
- [containers/image: registries.conf](https://github.com/containers/image/blob/main/docs/containers-registries.conf.5.md)
- [CRI-O 설정 및 reload](https://github.com/cri-o/cri-o/blob/main/docs/crio.conf.5.md)
- [Jenkins Pipeline: 노드 지정](https://www.jenkins.io/doc/pipeline/steps/workflow-durable-task-step/)
