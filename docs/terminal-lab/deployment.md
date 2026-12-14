# Infra CoreDNS 배치 및 운영 설정

[인덱스](README.md) · [검증 결과](validation.md)

## 1. Registry VM에 배치

기존 Zot이 실행되는 VM에 `infra-coredns`를 Rootful Podman 컨테이너로 추가하였다. 새 DNS 전용 VM 또는 Kubernetes Pod를 생성하지 않았다.

| 항목 | 값 |
|---|---|
| CoreDNS | 1.15.0 |
| Network | host |
| DNS 바인딩 | loopback 및 Registry 사설 IP의 TCP/UDP 53 |
| 자원 제한 | CPU 0.5 / RAM 128 MiB |
| 설정 관리 | 호스트의 `$HOME/dns-terminal-lab/` → 컨테이너 `/etc/coredns` bind mount |
| 영역 | aim.test |
| 레코드 방식 | hosts, TTL 60초 |
| UDP 응답 크기 | bufsize 1232 |
| 외부 질의 | 기존 업스트림 2개, sequential, cache 30 |
| 메트릭 설정 | Prometheus 127.0.0.1:9153 |
| SELinux | Enforcing 유지 |

53번 포트는 공용 네트워크 전체에 바인딩하지 않고 loopback과 사설 IP에서 수신하도록 구성했다. 실제 리스닝 소켓을 확인했다. Prometheus 접근 주소는 설정값이며, 팀 수집 시스템 연동을 완료했다는 뜻은 아니다.

## 2. Corefile 구성 예시 (문서용 재구성)

아래는 검증된 지시어와 구조를 설명하기 위한 예시이며 원본 배포 파일의 바이트 단위 복제본은 아니다. 실제 IP 및 업스트림 값은 해당 환경에서 확인한 값으로 치환해야 한다. `192.0.2.x`는 문서용 주소로, 외부 DNS 서버가 아니다.

```corefile
aim.test:53 {
    bind 127.0.0.1 192.0.2.10
    bufsize 1232
    acl {
        allow net 127.0.0.1/32
        allow net 192.0.2.10/32
        allow net 192.0.2.11/32
        allow net 192.0.2.12/32
        allow net 192.0.2.13/32
        block net *
    }
    hosts /etc/coredns/hosts {
        ttl 60
    }
    errors
    log
    prometheus 127.0.0.1:9153
}

.:53 {
    bind 127.0.0.1 192.0.2.10
    bufsize 1232
    acl {
        allow net 127.0.0.1/32
        allow net 192.0.2.10/32
        allow net 192.0.2.11/32
        allow net 192.0.2.12/32
        allow net 192.0.2.13/32
        block net *
    }
    forward . 192.0.2.53 192.0.2.54 {
        policy sequential
    }
    cache 30
    errors
    log
}
```

```text
192.0.2.10 registry.aim.test
192.0.2.11 jenkins.aim.test
192.0.2.12 ci.aim.test
192.0.2.13 k8s-control.aim.test
```

내부 영역과 루트 영역 모두 동일한 출발지 ACL을 사용한다. 외부 재귀 질의는 허용된 클라이언트에 한해 전달되도록 구성했다. 일반 클라이언트 대상 개방형 재귀 DNS를 목표로 하지 않는다.

기존 kind 실습의 `file` 플러그인 전환, PTR 및 와일드카드 검증은 별도 환경의 결과다. Terminal-lab의 hosts 프로파일을 동일하게 전환했다거나 없는 이름의 NXDOMAIN 동작을 검증했다고 기록하지 않는다.

## 3. 접근 제어의 범위

- 양쪽 영역의 ACL 마지막 규칙 `block net *` 확인.
- 허용 VM /32 및 loopback을 등록. Pod의 출발지 NAT 형태는 환경별로 확인해야 한다.
- Registry VM의 firewalld는 inactive. 임의 활성화하지 않았다.
- Terminal-lab의 보안 그룹은 모든 VM이 공유한다. TCP/UDP 53의 전체 허용 규칙을 변경하지 않았다.
- 허용/미허용 loopback 출발지로 직접 DNS 질의하여 ACL 동작을 검증했다. 원격 미허용 호스트의 보안 그룹 차단 검증은 아니다.
- DNS ACL은 요청에 대한 응답 권한 제어다. 패킷 도달 자체를 막는 네트워크 방화벽이나 DDoS 방어의 대체가 아니다.

## 4. 자동 재시작 설정

초기 RestartPolicy는 `no`였고 `podman-restart.service`도 disabled였다. 기존 컨테이너를 삭제하거나 재생성하지 않고 다음을 적용하였다.

```bash
sudo podman update --restart=always infra-coredns
sudo systemctl enable podman-restart.service
```

- 정책 변경 전후 같은 CoreDNS PID를 확인했다.
- 부팅 설정은 enabled로 확인. 실제 VM 재부팅은 수행하지 않았다.
- 기존 Zot Registry의 `unless-stopped` 정책은 변경하지 않았다. 부팅 서비스 활성화로 해당 정책의 적용 대상도 함께 부팅 시 시작할 수 있다.
- 별도 Zot 백업 컨테이너의 정책은 no로 유지.
- 장애 테스트는 컨테이너를 `podman stop` 또는 `podman kill`로 직접 중지하는 대신, 대상 PID를 확인한 뒤 호스트에서 SIGTERM을 보내 프로세스 종료를 유도했다.
- 1초 후 검사에서 새 PID와 RestartCount 증가(0 → 1), Zot의 동일 PID를 확인했다. 장애 중단 시간이 정확히 1초였다는 의미는 아니다.
- 실제 장애 도메인이 한 개인 구조이므로 VM/네트워크 장애까지 복구할 수 있는 HA 구성은 아니다.

재시작 정책을 되돌릴 경우 기존 값을 확인해 `podman update --restart=no infra-coredns`를 적용한다. 공용 부팅 서비스 비활성화는 다른 컨테이너의 부팅 정책에도 영향을 줄 수 있으므로 별도 검토가 필요하다.

## 참고

- [CoreDNS ACL](https://coredns.io/plugins/acl/)
- [CoreDNS hosts](https://coredns.io/plugins/hosts/)
- [CoreDNS forward](https://coredns.io/plugins/forward/)
- [CoreDNS bufsize](https://coredns.io/plugins/bufsize/)
- [Podman update / restart policy](https://docs.podman.io/en/latest/markdown/podman-update.1.html)
