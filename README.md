# moonbridge

Sunshine + Moonlight + WireGuard를 하나로 묶는 macOS 메뉴바 앱.
게임 스트리밍 호스트 설정의 모든 마찰(권한, 페어링, 외부 접속)을 없애는 것이 목표.

## 로드맵

- **M1 — Sunshine 매니저** ✅
  - 메뉴바에서 서비스 시작/중지/재시작, 상태 표시
  - 로그 기반 건강 진단 (인코더 실패 → "화면 기록 권한 없음"으로 번역)
  - 권한 설정 화면 바로가기, 원클릭 진단 리포트
  - Sunshine 웹 UI 네이티브 창 (인증서 경고 없음)
- **M2 — 연결 자동화** ✅: 내장 headscale WireGuard 네트워크, 페어링 3종(코드/QR/링크), Moonlight 호스트 자동 등록
- **M3 — 연결 안정화** ✅: 사전 점검 진단, Sunshine 크래시 자동 복구, 잠자기 방지, Wake-on-LAN 확인
- **M4 — 외부 접속** ✅: UPnP/NAT-PMP 자동 포트 개방(직결) + 원격 조정 서버 모드(자체 VPS)
- 향후: 네이티브 PIN 페어링, 로그인 시 자동 시작, Homebrew cask 배포

## 요구 사항

- macOS 13+
- [Sunshine](https://app.lizardbyte.dev/Sunshine) — `brew install lizardbyte/homebrew/sunshine`
- 네트워크 오버레이: `brew install headscale-cli tailscale`
- (외부 접속, 선택) UPnP용 `brew install miniupnpc libnatpmp`

## 온보딩: 새 기기 연결 (페어링)

호스트 메뉴바 → **기기 연결 → 새 기기 연결…** 을 누르면 6자리 코드·QR·링크가
한 세션으로 발급됩니다. 클라이언트 기기에서 표시된 명령을 실행하면 끝:

```bash
curl -fsSL http://<호스트IP>:47999/join/<코드> | sh
```

**클라이언트 기기에 필요한 것**

- `tailscale` — macOS는 `brew install tailscale`, 그 외는
  [tailscale.com/download](https://tailscale.com/download)
- 데몬(tailscaled)이 꺼져 있으면 조인 스크립트가 자동으로 시작합니다
  (`sudo` 비밀번호 1회 입력 — 네트워크 합류 자체도 관리자 권한이 필요합니다)

**알아둘 것**

- 코드와 키는 **1회용**이고 **15분 뒤 만료**됩니다. 오답 5회에도 세션이
  닫힙니다. 실패했다면 호스트에서 **새 코드를 발급**해 다시 실행하세요
  (같은 코드 재사용 불가).
- `failed to connect to local Tailscale service` 오류가 나면 tailscale
  데몬이 꺼진 것입니다. 구버전 스크립트를 받았다면 클라이언트에서
  `sudo brew services start tailscale` 실행 후 새 코드로 재시도하세요.
- 모바일 등 Moonlight 앱에서 붙는 기기는 조인 대신 **PIN 페어링**을
  사용합니다: 클라이언트 Moonlight에 호스트 추가 → 표시된 PIN을 호스트
  메뉴바 **기기 연결 → PIN으로 기기 페어링…** 에 입력.
- **같은 LAN의 Mac끼리는 네트워크 합류 없이도** 됩니다: 클라이언트
  메뉴바 → **스트리밍 받기…** 에서 호스트 IP를 직접 입력 → 연결. 첫 연결
  때 표시되는 PIN을 호스트 기기의 PIN 페어링 창에 입력하면 끝.

### 관리자 계정

- 계정을 만들기 전에는 메뉴바에 **계정 만들기…** 중심의 시작 메뉴만
  보입니다. 네이티브 화면에서 아이디/비밀번호를 만들면 전체 메뉴가
  열립니다. 이 비밀번호는 설정과 PIN 페어링에 쓰이며, Keychain에
  저장되어 다시 묻지 않습니다.
- 설정 창에서 호스트 이름과 **앱 목록**(클라이언트에 보이는 항목)을
  네이티브로 관리합니다. 세부 옵션은 창 하단 **고급 설정 (웹)…** 으로.
- **비밀번호를 잊었다면** 초기화:

  ```bash
  rm ~/.config/sunshine/sunshine_state.json
  brew services restart lizardbyte/homebrew/sunshine
  ```

  이후 **스트리밍 설정…** 을 열면 계정 생성 화면이 다시 나옵니다
  (기존 페어링된 기기는 유지됩니다 — 계정 정보만 초기화).

## 온보딩: 외부 접속(집 밖 연결) 설정

LAN 페어링과 집 안 스트리밍은 설정 없이 바로 됩니다. **집 밖에서 접속**하려면
공유기에서 이 Mac으로 향하는 포트가 열려 있어야 하고, moonbridge가 이를 자동화하지
못하는 경우(UPnP 꺼짐/미지원) 아래 순서로 진행하세요.

### 1단계 — 자동 개방 시도

메뉴바 → **외부 접속 (집 밖에서 연결)** 클릭. 성공하면 끝.
실패 시 뜨는 안내 창에 공유기 주소와 필요한 규칙이 정확히 표시됩니다.

### 2단계 — 공유기에서 직접 설정 (1분)

공유기 관리 페이지 접속 → 로그인 → 둘 중 하나:

- **UPnP 켜기** (이후 자동 개방 재시도), 또는
- **포트포워딩 2줄 추가**: `TCP 8383`, `UDP 3478` → 이 Mac의 IP

| 공유기 | 관리 페이지 | 비고 |
|---|---|---|
| ipTIME | http://192.168.0.1 | 고급설정 → NAT/라우터관리 → UPnP / 포트포워드 |
| KT (기가 와이파이) | http://172.30.1.254 | 계정은 공유기 라벨 참고 (기본 ktuser) |
| SK브로드밴드 | http://192.168.35.1 | 라벨의 관리자 계정 |
| LG U+ | http://192.168.219.1 | 라벨의 관리자 계정 |

**통신사 임대 공유기**: 관리자 계정이 기기 하단 라벨에 인쇄되어 있는 경우가
대부분입니다. 라벨에 없으면 해당 통신사 고객센터/앱에서 "포트포워딩 설정"을
요청할 수 있습니다 (원격으로 넣어주기도 합니다).

**일부 통신사 관리형 장비는 LAN에서 웹 관리가 아예 차단**되어 있습니다
(모든 관리 포트가 닫혀 있고 페이지가 열리지 않음). 이 경우 웹 설정은 불가능하며,
통신사 앱(마이케이티 등)이나 고객센터를 통해 포트포워딩을 요청하거나
아래 3단계 대안을 사용하세요.

### 3단계 — 공유기 설정이 불가능할 때의 대안

1. **IPv6 직결**: 양쪽 기기 모두 IPv6가 되면 포트포워딩 없이 직결이 가능합니다
   (한국 주요 통신사 IPv6 지원 확대 중). 별도 설정 불필요 — 자동 시도됩니다.
2. **VPS 릴레이 (무료 가능)**: VPS에 headscale+DERP를 올리고 moonbridge의
   조정 서버 주소만 바꾸면 어떤 네트워크에서도 동작합니다 (TCP 443 경유,
   카페/회사 와이파이에서도 차단되지 않음). Oracle Cloud Always Free 등
   무료 티어로도 충분합니다 (트래픽 대부분은 P2P 직결, 릴레이는 보조).
3. **브리지 모드 + 개인 공유기**: 통신사 장비를 브리지로 두고 설정 가능한
   공유기를 직접 연결.

## 빌드 & 실행

```bash
# 개발용: 맨 바이너리 실행
swift build && .build/debug/moonbridge &

# 배포용 .app 번들 (URL 스킴 등록, Dock 아이콘 없음, 안정적 권한 유지)
scripts/bundle.sh
cp -r .build/moonbridge.app /Applications/
open /Applications/moonbridge.app
```

메뉴바에 🌙 아이콘이 나타납니다. 첫 실행 시 **화면 기록**과 **손쉬운 사용**
권한을 요청하니 시스템 설정에서 허용하세요 (메뉴 → 진단에 바로가기 있음).

> 서명: 번들은 ad-hoc 서명입니다. 정식 배포(Gatekeeper 경고 제거)에는
> Apple Developer ID 서명 + 공증이 필요하지만, 소스 빌드/개인 사용에는 불필요합니다.

## 원격 조정 서버 모드 (자체 VPS)

공유기가 포트 개방을 지원하지 않으면(통신사 관리형 장비 등) 어디서든 접속
가능한 자체 조정 서버를 둘 수 있습니다. 저렴하거나 무료인 VPS(Oracle Cloud
Always Free 등)에 headscale을 올리고 아래 두 파일만 만들면 moonbridge가 원격
모드로 전환됩니다:

```
~/Library/Application Support/moonbridge/remote_control_url   # 예: https://hs.example.com
~/Library/Application Support/moonbridge/remote_api_key       # headscale API 키 (chmod 600)
```

- VPS에 `headscale` 설치 → `server_url: https://hs.example.com`, Let's Encrypt TLS,
  내장 DERP(`derp.server.enabled: true`, `verify_clients: true`), STUN(3478) 설정
- 도메인은 **DNS only(프록시 미사용)** 로 VPS IP를 가리켜야 함 — Cloudflare 프록시는
  tailscale 제어 프로토콜(ts2021)의 업그레이드 헤더를 제거하므로 동작하지 않음
- API 키: `headscale apikeys create` — moonbridge가 이 키로 페어링 키를 REST API로 발급

이 모드에서는 스트리밍 트래픽 대부분이 기기 간 P2P 직결(홀펀칭)이고, 직결이
안 되는 네트워크에서만 VPS의 DERP로 중계됩니다.

## 라이선스

GPL-3.0-or-later — [LICENSE](LICENSE) 참고. 기반 프로젝트인
[Sunshine](https://github.com/LizardByte/Sunshine)과
[Moonlight](https://github.com/moonlight-stream)이 GPL-3이며,
[headscale](https://github.com/juanfont/headscale)은 BSD-3입니다.
