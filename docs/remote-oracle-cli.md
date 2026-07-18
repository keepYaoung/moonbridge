# 원격 조정 서버 구축 — Oracle Cloud CLI 가이드

공유기 포트 개방이 불가능한 회선(통신사 관리형 장비, 관리 페이지 차단 등)에서
moonbridge의 **원격 조정 서버 모드**를 쓰기 위한 VPS를 Oracle Cloud
Always Free 티어에 CLI만으로 구축하는 절차. 모든 자원은 무료 한도 내에서
생성한다 (A1.Flex 소형 또는 E2.1.Micro).

> 요약: VPS에 headscale을 올리고 moonbridge에 주소·API 키 두 파일만 만들면,
> 기기들이 어떤 네트워크에서든 VPS를 통해 서로를 찾는다. 스트리밍 트래픽은
> 대부분 P2P 직결이고 VPS는 조정(+보조 중계)만 담당한다.

## 0. 준비

```bash
brew install oci-cli

# 브라우저 로그인 (테넌시 리전에 맞게 --region 조정: ap-seoul-1 / ap-chuncheon-1 …)
oci session authenticate --region ap-seoul-1 --profile-name moonbridge
```

세션 토큰은 1시간 만료(갱신 `oci session refresh --profile moonbridge`).
이후 모든 명령에 인증 플래그가 필요하므로 **함수**로 줄여 쓴다
(zsh는 변수에 담긴 명령을 단어 분리하지 않으므로 `OCI="oci …"` 방식은 안 됨):

```bash
ocip() { oci --profile moonbridge --auth security_token --region ap-osaka-1 "$@"; }
```

> **홈 리전 주의**: 로그인한 리전에 테넌시가 없으면 모든 호출이
> `EntityNotFound`/404 로 실패한다. 홈 리전을 모르면 후보 리전을 돌며
> 확인: `for R in ap-seoul-1 ap-chuncheon-1 ap-osaka-1 ap-tokyo-1; do
> ocip iam availability-domain list --region $R --compartment-id <테넌시OCID>
> >/dev/null 2>&1 && echo $R; done`

## 1. 테넌시 정보 조회

```bash
# 테넌시 OCID는 로그인 시 생성된 설정 파일에 이미 있다
TENANCY=$(awk -F= '/^\[moonbridge\]/{f=1} f && /^tenancy/{print $2; exit}' ~/.oci/config)

# 가용성 도메인
AD=$(ocip iam availability-domain list --compartment-id "$TENANCY" \
  --query 'data[0].name' --raw-output)

# 기존 자원 먼저 확인 — 이미 서버가 있다면 아래 '기존 서버 재사용' 절로
ocip network vcn list --compartment-id "$TENANCY" --query 'data[].{name:"display-name"}'
ocip compute instance list --compartment-id "$TENANCY" \
  --query 'data[?"lifecycle-state"!=`TERMINATED`].{name:"display-name",shape:shape}'
```

## 2. 네트워크 (VCN·서브넷·방화벽)

```bash
# VCN + 서브넷 (마법사 없이 최소 구성)
VCN=$($OCI network vcn create --compartment-id "$TENANCY" --cidr-block 10.9.0.0/16 \
  --display-name moonbridge-vcn --query data.id --raw-output)
IGW=$($OCI network internet-gateway create --compartment-id "$TENANCY" --vcn-id "$VCN" \
  --is-enabled true --display-name moonbridge-igw --query data.id --raw-output)
RT=$($OCI network vcn get --vcn-id "$VCN" --query 'data."default-route-table-id"' --raw-output)
$OCI network route-table update --rt-id "$RT" --force \
  --route-rules '[{"destination":"0.0.0.0/0","networkEntityId":"'$IGW'"}]'
SUBNET=$($OCI network subnet create --compartment-id "$TENANCY" --vcn-id "$VCN" \
  --cidr-block 10.9.0.0/24 --display-name moonbridge-subnet --query data.id --raw-output)

# 보안 목록: SSH 22, headscale 8383/tcp(제어+DERP), 3478/udp(STUN)
SL=$($OCI network vcn get --vcn-id "$VCN" --query 'data."default-security-list-id"' --raw-output)
$OCI network security-list update --security-list-id "$SL" --force \
  --ingress-security-rules '[
    {"protocol":"6","source":"0.0.0.0/0","tcpOptions":{"destinationPortRange":{"min":22,"max":22}}},
    {"protocol":"6","source":"0.0.0.0/0","tcpOptions":{"destinationPortRange":{"min":8383,"max":8383}}},
    {"protocol":"17","source":"0.0.0.0/0","udpOptions":{"destinationPortRange":{"min":3478,"max":3478}}}
  ]' \
  --egress-security-rules '[{"protocol":"all","destination":"0.0.0.0/0"}]'
```

## 3. 인스턴스 생성 (Always Free)

```bash
ssh-keygen -t ed25519 -N "" -f ~/.ssh/moonbridge-vps

# Ubuntu 24.04 (A1=aarch64) 최신 이미지
IMAGE=$($OCI compute image list --compartment-id "$TENANCY" \
  --operating-system "Canonical Ubuntu" --shape VM.Standard.A1.Flex \
  --sort-by TIMECREATED --sort-order DESC --query 'data[0].id' --raw-output)

# A1.Flex 1 OCPU / 6GB (무료 한도 내). 용량 부족 오류 시 E2.1.Micro로 대체.
INSTANCE=$($OCI compute instance launch --compartment-id "$TENANCY" \
  --availability-domain "$AD" --shape VM.Standard.A1.Flex \
  --shape-config '{"ocpus":1,"memoryInGBs":6}' \
  --image-id "$IMAGE" --subnet-id "$SUBNET" \
  --display-name moonbridge-relay --assign-public-ip true \
  --metadata '{"ssh_authorized_keys":"'"$(cat ~/.ssh/moonbridge-vps.pub)"'"}' \
  --query data.id --raw-output)

# 기동 대기 후 공인 IP
$OCI compute instance action --instance-id "$INSTANCE" --action SOFTRESET >/dev/null 2>&1 || true
VPS_IP=$($OCI compute instance list-vnics --instance-id "$INSTANCE" \
  --query 'data[0]."public-ip"' --raw-output)
echo "VPS: $VPS_IP"
```

## 4. headscale 설치 (SSH)

```bash
ssh -i ~/.ssh/moonbridge-vps ubuntu@$VPS_IP
```

VPS 안에서:

```bash
# 인스턴스 내부 방화벽 개방 (OCI Ubuntu 이미지는 기본 REJECT)
sudo iptables -I INPUT -p tcp --dport 8383 -j ACCEPT
sudo iptables -I INPUT -p udp --dport 3478 -j ACCEPT
sudo netfilter-persistent save 2>/dev/null || sudo apt-get install -y iptables-persistent

# headscale 바이너리 (아키텍처에 맞게: A1=arm64, E2=amd64)
HS_VER=0.29.2
ARCH=$(dpkg --print-architecture)
curl -fsSL -o /tmp/headscale.deb \
  "https://github.com/juanfont/headscale/releases/download/v${HS_VER}/headscale_${HS_VER}_linux_${ARCH}.deb"
sudo dpkg -i /tmp/headscale.deb

# 설정: server_url은 공인 IP 기준 (도메인+TLS는 아래 '업그레이드' 참고)
sudo tee /etc/headscale/config.yaml > /dev/null <<EOF
server_url: http://$(curl -s ifconfig.me):8383
listen_addr: 0.0.0.0:8383
metrics_listen_addr: 127.0.0.1:9090
private_key_path: /var/lib/headscale/private.key
noise:
  private_key_path: /var/lib/headscale/noise_private.key
prefixes:
  v4: 100.64.0.0/10
  v6: fd7a:115c:a1e0::/48
database:
  type: sqlite
  sqlite:
    path: /var/lib/headscale/db.sqlite
derp:
  server:
    enabled: true
    region_id: 999
    region_code: moonbridge
    region_name: moonbridge-vps
    stun_listen_addr: "0.0.0.0:3478"
    private_key_path: /var/lib/headscale/derp_private.key
    automatically_add_embedded_derp_region: true
  urls: []
  paths: []
disable_check_updates: true
dns:
  magic_dns: false
  override_local_dns: false
unix_socket: /var/run/headscale/headscale.sock
EOF

sudo systemctl enable --now headscale
headscale health || curl -s http://localhost:8383/health   # pass 확인

# moonbridge용 사용자 + API 키
sudo headscale users create moonbridge
sudo headscale apikeys create --expiration 999d   # 출력된 키를 복사
```

## 5. moonbridge를 원격 모드로 전환 (호스트 Mac)

```bash
APPDIR="$HOME/Library/Application Support/moonbridge"
mkdir -p "$APPDIR"
echo "http://<VPS_IP>:8383" > "$APPDIR/remote_control_url"
echo "<API_키>" > "$APPDIR/remote_api_key"
chmod 600 "$APPDIR/remote_api_key"
```

moonbridge를 재시작하면 메뉴의 네트워크 줄이 **"● 원격 (http://…)"** 으로
바뀐다. 이후 **집 밖 기기 연결(코드 발급)…** 으로 발급되는 조인 명령의
`--login-server`가 VPS 주소가 되므로, 어떤 네트워크의 기기든 조인 가능.
호스트 Mac 자신도 한 번 조인해야 한다(발급된 명령을 호스트에서 실행).

## 6. 확인

```bash
curl -s http://<VPS_IP>:8383/health        # {"status":"pass"}
tailscale status                            # 양쪽 기기 오버레이 확인
```

## 기존 서버 재사용 (이미 headscale VPS가 있는 경우)

인스턴스 목록에 예전 서버가 보이면 새로 만들지 말고 재사용한다:

```bash
# 공인 IP 확인 후 헬스체크
VPS_IP=$(ocip compute instance list-vnics --instance-id <인스턴스OCID> \
  --query 'data[0]."public-ip"' --raw-output)
curl -s https://<도메인 또는 IP:8383>/health     # {"status":"pass"} 면 가동 중

# 기기별 API 키 발급 (SSH 가능할 때 — 기기마다 별도 키 권장)
ssh -i <키파일> ubuntu@$VPS_IP \
  'sudo headscale apikeys create --expiration 999d'

# SSH 없이도, 유효한 키가 하나 있으면 REST로 신규 발급·회전 가능
curl -s -X POST -H "Authorization: Bearer <기존키>" -H "Content-Type: application/json" \
  -d '{"expiration":"2029-01-01T00:00:00Z"}' https://<서버>/api/v1/apikey
# 옛 키 폐기
curl -s -X POST -H "Authorization: Bearer <새키>" -H "Content-Type: application/json" \
  -d '{"prefix":"hskey-api-XXXX-***"}' https://<서버>/api/v1/apikey/expire
```

기기의 tailscale이 예전에 이 서버로 로그인한 적이 있다면, 데몬만 켜도
저장된 상태로 자동 재합류한다 (`tailscale status`로 확인).

## 업그레이드: 도메인 + TLS (선택, 권장)

평문 HTTP에서도 제어 채널은 tailscale의 ts2021(Noise)로 자체 암호화되지만,
**DERP 중계 폴백은 TLS가 있어야 안정적**이다. P2P 직결이 안 되는 네트워크
(일부 회사/카페 와이파이)까지 커버하려면:

1. 도메인의 A 레코드를 VPS IP로 (프록시 없이 **DNS only** — Cloudflare
   프록시는 ts2021 업그레이드 헤더를 제거함)
2. `config.yaml`에서 `server_url: https://도메인`,
   `listen_addr: 0.0.0.0:443`, `tls_letsencrypt_hostname: 도메인` 설정
3. 보안 목록/iptables에 443 추가, moonbridge의 `remote_control_url` 갱신
4. 기존 조인 기기는 재조인 필요 (login-server 변경)

## 비용 메모

A1.Flex(1 OCPU/6GB)·E2.1.Micro, VCN, 공인 IP 1개 모두 Always Free 한도
내다. 단 A1은 테넌시 전체 합산 4 OCPU/24GB까지가 무료이므로 기존 A1
인스턴스가 있으면 합산을 확인할 것.
