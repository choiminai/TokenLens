<p align="center">
  <img src="assets/icon.png" width="128" height="128" alt="TokenLens 아이콘" />
</p>

<h1 align="center">TokenLens</h1>

<p align="center">
  <strong>AI가 적은 토큰으로 macOS 화면을 빠르게 읽을 수 있게 해주는 초경량 메뉴바 OCR 앱 & 로컬 MCP 서버</strong>
</p>

<p align="center">
  <a href="README.md">English</a> | <strong>한국어</strong>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-14.0%2B-000000?logo=apple" alt="macOS 14+" />
  <img src="https://img.shields.io/badge/Swift-6.0-F05138?logo=swift&logoColor=white" alt="Swift 6" />
  <img src="https://img.shields.io/badge/MCP-stdio%20JSON--RPC%202.0-10B981" alt="MCP Ready" />
  <img src="https://img.shields.io/badge/License-MIT-blue" alt="MIT License" />
</p>

---

## 왜 TokenLens인가요?

AI에게 레티나 고해상도 스크린샷을 매번 이미지로 올리면 토큰이 크게 소모되고, 배경에 띄워둔 불필요한 창까지 함께 전송됩니다. **TokenLens**는 macOS 네이티브 **ScreenCaptureKit**과 100% 로컬 **Apple Vision OCR**을 사용해, 화면 내용을 **좌상단 원점 `0~1000` 좌표가 포함된 초저토큰 구조화 텍스트**로 즉시 변환합니다.

- **외부 의존성 0개** — 순수 네이티브 Swift(`AppKit`, `Carbon`, `ScreenCaptureKit`, `Vision`, `ServiceManagement`)로 빌드된 단일 앱.
- **권한 단 1개** — macOS *화면 및 시스템 오디오 녹음* 권한만 필요(손쉬운 사용 권한 불필요).
- **2가지 사용 방식** — 평소엔 2키 단축키(`⌥X` / `⌥Z`)로 즉시 복사하고, 필요할 땐 내장 `--mcp` 서버를 AI 에이전트(Antigravity, Claude Desktop, Cursor 등)에 연결해 자동 호출.

---

## 주요 기능

### 1. 메뉴바 전역 단축키 (MCP 연결 없이 단독 사용 가능)
- **`Option + X`** (`⌥X`) — 현재 **활성 창**만 캡처 → 로컬 OCR → 클립보드 복사.
- **`Option + Z`** (`⌥Z`) — 마우스 커서가 있는 **전체 화면** 캡처 → 로컬 OCR → 클립보드 복사.
- **로그인 시 자동 실행** — macOS 공식 `SMAppService.mainApp` 기반 메뉴바 토글.
- **MCP 명령어 원클릭 복사** — 현재 앱 경로 기준 `--mcp` 실행 명령어를 클립보드에 즉시 복사.
- **Dock 미표시** — 상단 메뉴바에만 깔끔하게 상주(`LSUIElement = true`)하며 포커스를 뺏지 않는 우측 상단 HUD 알림 표시.

### 2. AI 토큰 절감에 최적화된 OCR 후처리
- **아이콘 오인식 노이즈 필터링** — 낮은 신뢰도(`0.5` 미만) 및 UI 아이콘 오인식 기호 제거(한글·숫자가 포함된 짧은 버튼명/페이지 번호는 유지).
- **같은 줄 텍스트 병합** — 같은 행의 텍스트를 하나로 합치고 가장 왼쪽 `[x, y]` 좌표만 대표 표기, 열 간격이 넓으면 `" | "`로 구조 유지.
- **다단 구역 분리 + 표 보호** — 세로 여백(gutter)을 감지해 `[Top]` / `[Left]` / `[Main]` / `[Right]` / `[Bottom]` 구역을 분리하되, 행이 나란히 정렬된 표/키-값 목록은 쪼개지 않고 보호.
- **제목 위계 표시** — 주변보다 큰 제목 텍스트에는 자동으로 `# ` 마크다운 힌트 추가.
- **다국어 UI 자동 전환** — macOS 시스템 언어에 따라 메뉴바·HUD 안내 문구가 한국어/영어로 자동 표시됩니다.

출력 예시:
```text
[App: Safari | Window: GitHub]
[Top]
[545, 29] github.com

[Left]
[91, 140] Home
[100, 172] Pull requests
[85, 204] Issues

[Main]
[499, 250] # 소프트웨어 개발은 여전히 여러분이 시작합니다
[286, 424] 이메일을 입력하세요 | GitHub 가입
```

### 3. 내장 로컬 MCP 서버 (`--mcp`)
별도 서버 설치 없이 앱 바이너리에 `--mcp` 인자만 붙여 실행하면 표준 stdio JSON-RPC 2.0 MCP 서버로 동작합니다(모든 로그는 `stderr`로만 출력).

| 도구 이름 | 설명 |
| :--- | :--- |
| `list_windows` | 현재 열려 있는 일반 앱 창 목록(`window_id`, `app_name`, `window_title`)을 최상단 Z-order 순으로 반환. |
| `read_active_window` | 현재 활성 창을 캡처·OCR해 구조화된 텍스트와 `0~1000` 좌표를 반환. |
| `read_full_screen` | 주 디스플레이 전체 화면을 캡처·OCR해 텍스트와 좌표를 반환. |
| `read_window` | `window_id`로 지정한 특정 백그라운드 창만 캡처·OCR해 반환. |
| `capture_window_image` | 온디맨드 시각 확인: 차트·색상·토글 상태 등 픽셀이 꼭 필요할 때만 지정 창(또는 `0~1000` 크롭 영역)을 경량 JPEG 이미지로 반환. |

---

## 설치 방법

### 릴리즈(`.dmg`) 다운로드
1. [Releases](https://github.com/choiminai/TokenLens/releases) 페이지에서 최신 **`TokenLens-*.dmg`**를 다운로드합니다.
2. `.dmg`를 열고 **`TokenLens.app`**을 **`Applications`** 폴더로 드래그합니다.
3. 무료 오픈소스 빌드(Apple 유료 공증 미적용)이므로 최초 1회 터미널에서 아래 명령어로 격리 속성을 해제해 주세요:
   ```bash
   xattr -cr /Applications/TokenLens.app
   ```
4. `TokenLens`를 실행한 뒤 상단 메뉴바 아이콘 → **`화면 기록 권한 설정 열기...`**에서 **TokenLens** 권한을 켜고 앱을 재실행하면 바로 사용할 수 있습니다.

---

## MCP 연동 방법 (선택 사항)

Antigravity(`~/.gemini/config/mcp_config.json`), Claude Desktop, Cursor 등의 MCP 설정 파일에 아래 항목을 추가하세요:

```json
{
  "mcpServers": {
    "tokenlens": {
      "command": "/Applications/TokenLens.app/Contents/MacOS/TokenLens",
      "args": ["--mcp"]
    }
  }
}
```

> **권한 참고**: MCP 모드에서는 `TokenLens --mcp`가 호스트 앱의 하위 프로세스로 실행되므로, macOS **화면 및 시스템 오디오 녹음** 설정에서 **호스트 앱(Antigravity, Claude, Cursor 등)**에도 권한을 허용해 주세요.

---

## 소스에서 직접 빌드하기

**macOS 14.0+** 및 **Xcode / Swift 6.0+** 환경이 필요합니다.

```bash
git clone https://github.com/choiminai/TokenLens.git
cd TokenLens

# 릴리즈 .app 번들 빌드 (build/TokenLens.app 생성)
./scripts/build_app.sh

# 설치용 .dmg 생성 (build/TokenLens-1.0.0.dmg 생성)
./scripts/create_dmg.sh
```

---

## 라이선스

[MIT License](LICENSE) © 2026 choiminai
