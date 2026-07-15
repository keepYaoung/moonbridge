# eclipse

Sunshine + Moonlight + WireGuard를 하나로 묶는 macOS 메뉴바 앱.
게임 스트리밍 호스트 설정의 모든 마찰(권한, 페어링, 외부 접속)을 없애는 것이 목표.

## 로드맵

- **M1 — Sunshine 매니저** ← 현재
  - 메뉴바에서 서비스 시작/중지/재시작, 상태 표시
  - 로그 기반 건강 진단 (인코더 실패 → "화면 기록 권한 없음"으로 번역)
  - 권한 설정 화면 바로가기, 원클릭 진단 리포트
- **M2 — 연결 자동화**: tsnet 내장 WireGuard 네트워크, QR 페어링, Moonlight 호스트 자동 등록
- **M3 — 연결 안정화**: 사전 점검, 자동 재시도, 잠자기 방지, Wake-on-LAN
- **M4 — 릴레이 제로**: UPnP/NAT-PMP 자동 포트 개방으로 외부 서버 없는 직결 모드

## 요구 사항

- macOS 13+
- [Sunshine](https://app.lizardbyte.dev/Sunshine) — `brew install lizardbyte/homebrew/sunshine`

## 빌드 & 실행

```bash
swift build -c release
.build/release/eclipse &
```

메뉴바에 🌙 아이콘이 나타납니다.
