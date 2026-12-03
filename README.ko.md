# PortMonitor

macOS 메뉴 바에서 **내가 띄운 로컬 개발 서버만** 보여주는 작은 네이티브 앱입니다. `node`, `python`, `vite`, `rails`, Docker 컨테이너, `kubectl port-forward` 등이 연 포트를 한눈에 보고, 클릭 한 번으로 열기·복사·종료할 수 있습니다.

시스템 데몬이나 Chrome·Slack·Spotify가 연 포트는 보이지 않습니다.

[English README](README.md)

<img src="docs/screenshot-ko.png" width="314" alt="PortMonitor 메뉴">

## 기능

- **개발 서버만 표시:** 런타임 화이트리스트(node, deno, bun, python, ruby, php, java, go, dotnet, postgres, redis, mysql, nginx 등)에 있는 것만 보여줍니다. 다른 앱 번들 안의 실행 파일(Electron 앱, Chrome 등)과 ControlCenter/AirPlay(5000/7000번)는 숨깁니다.
- **알아보기 쉬운 이름:** Vite를 실행 중인 `node`는 `vite`로, `python -m uvicorn`은 `uvicorn`으로 표시하고, 서버를 띄운 **프로젝트 폴더 이름**을 괄호 안에 붙입니다.
- **프로젝트별 묶음:** 같은 git 저장소의 서버(예: 모노레포의 `apps/web`, `apps/api`)와 Docker Compose 프로젝트를 한 줄로 묶고, 하위 메뉴에 서버별 포트를 보여줍니다.
- **컨테이너:** Docker Desktop, OrbStack, Colima, Rancher Desktop(`docker` CLI 사용)과 Podman을 지원합니다. 컨테이너는 `docker stop`으로 멈추므로 Docker 엔진 자체는 꺼지지 않습니다.
- **Homebrew 서비스:** `brew services`로 띄운 postgres, redis 등은 `brew services stop`으로 멈춥니다. 그냥 kill하면 launchd가 다시 띄우기 때문입니다.
- **터널:** `kubectl port-forward`(`svc/api · 네임스페이스`), SSH 터널(`→ db.internal:5432 via bastion`), ngrok, cloudflared quick tunnel을 표시하고, 공개 중인 로컬 포트에 **공개 URL**을 연결해 보여줍니다.
- **포트별 동작:** 브라우저에서 열기, localhost URL 복사, 휴대폰 테스트용 **LAN URL 복사**(0.0.0.0에서 대기 중일 때만), 공개 URL 복사, 에디터로 열기(Cursor, VS Code, Windsurf, Zed 등 자동 감지), Finder에서 보기를 제공합니다.
- **⌥ Option:** 메뉴가 열린 상태에서 Option 키를 누르면 모든 줄이 클릭 한 번으로 바로 **종료/중지**하는 줄로 바뀝니다.
- **상세 정보:** 하위 메뉴 맨 위에 PID, 작업 디렉터리, 전체 명령줄, 가동 시간, 메모리, 네트워크 노출 여부가 회색 줄로 표시됩니다.
- **잊힌 서버 정리:** 터미널이 닫혀 남은 서버나 24시간 넘게 실행 중인 서버를 따로 모아 "모두 종료"할 수 있습니다.
- **서버 종료 알림(선택):** 직접 끄지 않았는데 서버가 사라지면 알림을 보냅니다.
- **기타:** 로그인 시 자동 실행을 지원하고, 시스템 언어에 따라 한국어/영어로 표시합니다.
- **의존성 없음:** Swift와 AppKit만 쓰고 `swiftc`로 빌드합니다. Xcode 프로젝트가 필요 없습니다.

## 설치

**다운로드:** [Releases](https://github.com/coldlose/portmonitor/releases)에서 `PortMonitor-x.y.z.dmg`를 받아 열고, **PortMonitor**를 **Applications** 폴더로 끌어다 놓으세요. 같은 앱의 `.zip`도 함께 올라가 있습니다. 공증(notarization)을 받지 않은 앱이라 첫 실행 때 macOS가 막습니다. 우클릭 → **열기**를 하거나, **시스템 설정 → 개인정보 보호 및 보안**에서 허용하거나, 아래 명령을 실행하세요.

```sh
xattr -dr com.apple.quarantine /Applications/PortMonitor.app
```

**소스에서 빌드:** macOS 13 이상과 Command Line Tools(`xcode-select --install`)가 필요합니다.

```sh
./build.sh --run          # build/PortMonitor.app 빌드 후 실행
./build.sh --universal    # arm64 + x86_64
```

## 설정

**설정 → 설정 파일 열기…**를 누르면 `~/.config/portmonitor/config.json`이 만들어집니다. 파일을 저장하면 자동으로 반영되며, 키는 모두 선택 사항입니다. 각 키의 설명은 [영문 README](README.md#configuration)를 참고하세요.

```json
{
  "includeProcesses": ["air", "hugo"],
  "excludeProcesses": ["java"],
  "hidePorts": [5432],
  "refreshInterval": 5,
  "terminateTimeout": 2,
  "staleAfterHours": 24,
  "editor": "Cursor"
}
```

## 기여

기본 런타임 목록, 도구 이름, HTTP가 아닌 포트 목록은 [`Sources/Config.swift`](Sources/Config.swift) 맨 위에 있습니다. 런타임이나 프레임워크 추가는 보통 한 줄짜리 PR이면 됩니다. 테스트는 `./test.sh`로 실행합니다.

## 라이선스

[MIT](LICENSE)
