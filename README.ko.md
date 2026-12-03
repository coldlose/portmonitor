<p align="center">
  <img src="Resources/AppIcon.png" width="128" alt="PortMonitor 아이콘">
</p>

<h1 align="center">PortMonitor</h1>

<p align="center">
  포트 범위를 설정할 필요 없이 <b>내가 띄운 개발 서버만</b> 찾아서 보여주는 macOS 메뉴 바 앱입니다.<br>
  클릭 한 번으로 열고, 복사하고, 끌 수 있습니다.
</p>

<p align="center">
  <a href="https://github.com/coldlose/portmonitor/releases/latest/download/PortMonitor.dmg"><b>다운로드</b></a> ·
  <a href="README.md">English</a>
</p>

<p align="center">
  <img src="docs/screenshot-ko.png" width="314" alt="PortMonitor 메뉴">
</p>

## 설치

1. **[PortMonitor.dmg](https://github.com/coldlose/portmonitor/releases/latest/download/PortMonitor.dmg)**를 받습니다. 다른 버전은 [Releases](https://github.com/coldlose/portmonitor/releases)에 있습니다.
2. 열어서 **PortMonitor**를 **Applications** 폴더로 끌어다 놓습니다.
3. 공증받지 않은 앱이라 첫 실행 때 macOS가 막습니다. 아래 명령을 한 번 실행한 뒤 앱을 여세요.
   ```sh
   xattr -dr com.apple.quarantine /Applications/PortMonitor.app
   ```

macOS 13 이상에서 동작합니다(Apple Silicon, Intel 모두 지원).

<details>
<summary>소스에서 빌드</summary>

Command Line Tools(`xcode-select --install`)만 있으면 됩니다. 다른 의존성은 없습니다.

```sh
git clone https://github.com/coldlose/portmonitor.git
cd portmonitor
./build.sh --run        # 그 밖에 --universal, --dmg, --zip, --version 1.2.3
```
</details>

## 기능

- **개발 서버만 표시:** 포트 번호가 아니라 프로세스 종류(node, python, ruby, go, java, postgres, redis 등)로 찾기 때문에 어떤 포트든 잡힙니다. 시스템 서비스나 다른 앱이 연 포트는 숨깁니다.
- **무엇이 떠 있는지 바로 확인:** 실제 도구 이름(`vite`, `next`, `uvicorn`)과 프로젝트 폴더를 보여줍니다. 같은 저장소의 서버와 Docker Compose 컨테이너는 한 줄로 묶습니다.
- **컨테이너와 서비스:** Docker Desktop, OrbStack, Colima, Rancher Desktop, Podman을 지원합니다. `brew services`로 띄운 서비스도 올바른 방법으로 멈춥니다.
- **터널:** `kubectl port-forward`, SSH 터널, ngrok, cloudflared를 표시하고 공개 URL도 보여줍니다.
- **클릭 한 번으로:** 브라우저에서 열기, URL 복사, 휴대폰 테스트용 LAN URL 복사, 에디터나 Finder로 프로젝트 열기를 할 수 있습니다.
- **안전한 종료:** **⌥ Option**을 누른 채 클릭하면 종료됩니다. `npm run dev` 같은 터미널 작업은 Ctrl+C처럼 깔끔하게 정리하고, 재사용된 PID는 절대 죽이지 않습니다.
- **정리:** 잊힌 서버를 찾아주고, 서버가 예기치 않게 꺼지면 알림을 보내며, 로그인 시 자동 실행도 됩니다.

## 설정

**설정 → 설정 파일 열기…**를 누르면 `~/.config/portmonitor/config.json`이 만들어집니다. 키는 모두 선택 사항이고, 저장하면 바로 반영됩니다.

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

`terminateTimeout`은 강제 종료 전까지 기다리는 시간(초)입니다. `staleAfterHours`는 이 시간 넘게 떠 있으면 잊힌 서버로 보는 기준이고, `0`이면 끕니다. `editor`를 비우면 Cursor, VS Code, Windsurf, Zed 순으로 설치된 것을 씁니다.

## 동작 방식

`lsof`로 대기 중인 소켓을 읽고, 실행 파일이 개발 런타임인 프로세스만 남깁니다. 그다음 `ps`, `docker ps`, `podman ps`, `launchctl`, 로컬 ngrok/cloudflared API에서 정보를 더합니다. 현재 사용자의 프로세스만 보기 때문에 `sudo`가 필요 없습니다.

## 기여

런타임, 도구 이름 같은 기본 목록은 [`Sources/Config.swift`](Sources/Config.swift) 맨 위에 있어서, 추가는 보통 한 줄짜리 PR이면 됩니다. 변경 전에 `./test.sh`로 테스트를 돌려 주세요(CI에서도 돌아갑니다).

## 라이선스

[MIT](LICENSE)
