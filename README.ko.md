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

<p align="center">
  <img src="assets/comparison-ko.png" width="100%" alt="TokenLens 전후 비교: macOS 일반 스크린샷(약 1,600 비전 토큰) vs TokenLens OCR 출력(약 210 텍스트 토큰, -87%)" />
</p>

---

## 왜 TokenLens인가요?

AI에게 macOS 스크린샷을 매번 이미지로 올리면 토큰이 크게 소모되고, 배경에 띄워둔 불필요한 창까지 함께 전송됩니다. **TokenLens**는 macOS 네이티브 **ScreenCaptureKit**과 100% 로컬 **Apple Vision OCR**을 사용해, 화면 내용을 **구역이 정리된 초저토큰 텍스트**로 즉시 변환합니다(UI 위치 안내나 부분 크롭이 필요할 때는 `0~1000` 좌표를 선택 옵션으로 켤 수 있습니다).

- **외부 의존성 0개** — 순수 네이티브 Swift(`AppKit`, `Carbon`, `ScreenCaptureKit`, `Vision`, `ServiceManagement`)로 빌드된 단일 앱.
- **권한 단 1개** — macOS *화면 및 시스템 오디오 녹음* 권한만 필요(손쉬운 사용 권한 불필요).
- **2가지 사용 방식** — 평소엔 2키 단축키(`⌥X` / `⌥Z`)로 즉시 복사하고, 필요할 땐 내장 `--mcp` 서버를 AI 에이전트(Antigravity, Claude Desktop, Cursor 등)에 연결해 자동 호출.

---

## 주요 기능

### 1. 메뉴바 전역 단축키 (MCP 연결 없이 단독 사용 가능)
- **`Option + X`** (`⌥X`) — 현재 **활성 창**만 캡처 → 로컬 OCR → 클립보드 복사 *(메뉴바 `단축키 설정...`에서 변경 가능)*.
- **`Option + Z`** (`⌥Z`) — 마우스 커서가 있는 **전체 화면** 캡처 → 로컬 OCR → 클립보드 복사 *(메뉴바 `단축키 설정...`에서 변경 가능)*.
- **좌표 포함 선택 토글** — 기본은 최소 토큰을 위해 꺼져 있으며, UI 위치 안내가 필요할 때 메뉴바 **`좌표 포함 ([x,y])`**를 켜서 `0~1000` 좌표를 포함할 수 있습니다.
- **로그인 시 자동 실행** — macOS 공식 `SMAppService.mainApp` 기반 메뉴바 토글.
- **MCP 명령어 원클릭 복사** — 현재 앱 경로 기준 `--mcp` 실행 명령어를 클립보드에 즉시 복사.
- **Dock 미표시** — 상단 메뉴바에만 깔끔하게 상주(`LSUIElement = true`)하며 포커스를 뺏지 않는 우측 상단 HUD 알림 표시.

### 2. AI 토큰 절감에 최적화된 OCR 후처리
- **아이콘 오인식 노이즈 필터링** — 낮은 신뢰도(`0.5` 미만) 및 UI 아이콘 오인식 기호 제거(한글·숫자가 포함된 짧은 버튼명/페이지 번호는 유지).
- **같은 줄 병합 & 선택적 좌표** — 같은 행의 텍스트를 하나로 합치고(열 간격이 넓으면 `" | "`로 구조 유지), 기본은 좌표를 생략해 토큰을 15~25% 더 절감합니다. 좌표를 켠 경우에도 압축된 `[x,y]` 표기와 `[Main]` 연속 문단 좌표 생략을 적용합니다.
- **다단 구역 분리 + 표 보호** — 세로 여백(gutter)을 감지해 `[Top]` / `[Left]` / `[Main]` / `[Right]` / `[Bottom]` 구역을 분리하되, 행이 나란히 정렬된 표/키-값 목록은 쪼개지 않고 보호.
- **제목 위계 표시** — 주변보다 큰 제목 텍스트에는 자동으로 `# ` 마크다운 힌트 추가.
- **다국어 UI 자동 전환** — macOS 시스템 언어에 따라 메뉴바·HUD 안내 문구가 한국어/영어로 자동 표시됩니다.

출력 예시 (기본 최소 토큰 모드):
```text
[App: Safari | Window: GitHub]
[Top]
github.com

[Left]
Home
Pull requests
Issues

[Main]
# 소프트웨어 개발은 여전히 여러분이 시작합니다
이메일을 입력하세요 | GitHub 가입
```

### 3. 내장 로컬 MCP 서버 (`--mcp`)
별도 서버 설치 없이 앱 바이너리에 `--mcp` 인자만 붙여 실행하면 표준 stdio JSON-RPC 2.0 MCP 서버로 동작합니다(모든 로그는 `stderr`로만 출력).

| 도구 이름 | 설명 |
| :--- | :--- |
| `list_windows` | 현재 열려 있는 일반 앱 창 목록(`window_id`, `app_name`, `window_title`)을 최상단 Z-order 순으로 반환. |
| `read_active_window` | 현재 활성 창을 캡처·OCR해 구조화된 텍스트를 반환 (`diff: true`, `coords: true`, `section: "main"` 지원). |
| `read_full_screen` | 주 디스플레이 전체 화면을 캡처·OCR해 구조화된 텍스트를 반환 (`diff`, `coords`, `section` 지원). |
| `read_window` | `window_id`로 지정한 특정 백그라운드 창만 캡처·OCR해 반환 (`diff`, `coords`, `section` 지원). |
| `capture_window_image` | 온디맨드 시각 확인: 차트·색상·토글 상태 등 픽셀이 꼭 필요할 때만 지정 창(또는 `0~1000` 크롭 영역)을 경량 JPEG 이미지로 반환. |

#### Diff 모드(`diff: true`)란 무엇인가요?
AI와 여러 번 대화를 주고받으며 같은 창(터미널 빌드 화면, 브라우저 설정 창 등)을 계속 확인할 때, 매번 화면 전체 50줄을 통째로 다시 읽으면 토큰이 크게 낭비됩니다.

쉽게 말해 **책 한 페이지를 AI에게 한 번 보여준 뒤, 다음 차례부터는 "방금 바뀐 2줄만"** 콕 집어 전달하는 기능입니다:

- **1회차 (`diff: true`)**: 아직 이전 기록이 없으므로 자동으로 **화면 전체**를 읽어 메모리에 저장합니다 (예: 29줄 / 1,660자).
- **2회차 (`diff: true`)**: 직전 대비 **추가(`+`)·삭제(`-`)된 줄만** 최신 `[x, y]` 좌표와 함께 반환합니다. 바뀐 내용이 없으면 `Diff: no changes` **딱 1줄**만 보내 **토큰을 최대 ~90% 절약**합니다:
  ```text
  [App: Terminal | Window: zsh | Diff: +2 / -1 lines]
  - [120, 620] Building...
  + [120, 620] Build failed (1 error)
  + [120, 650] Sources/App.swift:42: missing return
  ```
- **스크롤 안전 & 자동 전체 복귀**: 텍스트 기준으로 비교해 스크롤 때문에 전체가 바뀐 것으로 오판하지 않으며, 탭 전환이나 페이지 이동처럼 **화면의 50% 이상이 바뀌면 자동으로 전체 출력으로 전환**됩니다.
- **단축키 사용자는 신경 쓸 필요 없음**: Diff 모드는 **AI(MCP) 전용 백그라운드 기능**입니다. 사람이 직접 누르는 `Option + X` / `Option + Z`는 헷갈리지 않게 **항상 화면 전체를 복사**합니다.

---

## 설치 방법 (초보자 1분 따라하기)

### 1단계. 다운로드 및 응용 프로그램 폴더 복사
1. [Releases](https://github.com/choiminai/TokenLens/releases) 페이지에서 최신 **`TokenLens-*.dmg`** 파일을 다운로드합니다.
2. 다운로드한 `.dmg` 파일을 더블클릭하고, **`TokenLens.app`**을 **`Applications`(응용 프로그램)** 폴더로 드래그합니다.

### 2단계. 최초 1회 실행 허용 (터미널 10초 작업)
TokenLens는 Apple 유료 공증(연 $99)이 적용되지 않은 무료 오픈소스 앱이라, 처음 열 때 macOS가 실행을 막습니다. 아래 한 줄만 딱 한 번 입력하면 이후로는 일반 앱처럼 바로 열립니다.

1. **`Command (⌘) + Space`** (Spotlight)를 누르고 **`터미널`**을 입력한 뒤 **Enter**를 누릅니다.
2. 아래 명령어를 복사해 터미널에 붙여넣고 **Enter**를 누릅니다:
   ```bash
   xattr -cr /Applications/TokenLens.app
   ```
   *(성공하면 아무 메시지도 뜨지 않는 것이 정상입니다. 이제 터미널 창을 닫아도 됩니다.)*

### 3단계. 화면 기록 권한 켜기 & 바로 사용하기
1. **응용 프로그램** 폴더(또는 Spotlight)에서 **`TokenLens`**를 실행합니다.
   - **별도의 창이나 Dock 아이콘은 뜨지 않는 것이 정상입니다!** 화면 **오른쪽 상단 메뉴바**에서 카메라 뷰파인더 모양 아이콘을 확인하세요.
2. 상단 메뉴바의 **TokenLens** 아이콘 클릭 → **`화면 기록 권한 설정 열기...`**를 누릅니다.
3. 목록에서 **`TokenLens`** 스위치를 켭니다. (macOS가 **종료 후 재실행**을 물으면 눌러주시고, 뜨지 않으면 메뉴바에서 **종료 (Quit)** 후 `TokenLens`를 다시 실행하세요.)
4. 완료! 이제 아무 앱에서나 **`Option + X`**(활성 창) 또는 **`Option + Z`**(전체 화면)를 누른 뒤, 원하는 곳에 **`Command + V`**로 붙여넣으면 됩니다.

### 자주 묻는 질문 (FAQ)
- **`xattr -cr` 명령어는 안전한가요?**
  네. 인터넷에서 내려받은 파일에 macOS가 자동으로 붙이는 임시 격리 태그만 해제하는 공식 명령어입니다. TokenLens는 100% 오픈소스이며 외부 서버로 데이터를 전혀 전송하지 않고 맥북 내장 Apple Vision 엔진으로만 동작합니다.
- **실행했는데 상단 메뉴바에 아이콘이 안 보여요 (노치 맥북)**
  상단 메뉴바에 다른 앱 아이콘이 많으면 새로 켠 앱이 노치 뒤에 가려질 수 있습니다. 바탕화면을 한 번 클릭해 아이콘이 나타나면, **`Command (⌘)` 키를 누른 채로 아이콘을 오른쪽(Wi-Fi/배터리 쪽)으로 드래그**해 두면 앞으로 항상 보입니다.
- **권한을 켰는데 단축키가 반응하지 않아요**
  macOS 정책상 화면 기록 권한을 켠 뒤 앱을 **한 번 종료했다가 다시 실행**해야 적용됩니다. 메뉴바에서 `종료 (Quit)` 후 응용 프로그램 폴더에서 다시 실행해 주세요.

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
