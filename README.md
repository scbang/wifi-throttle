# WiFiThrottle

macOS 메뉴바에서 지금 연결된 Wi‑Fi의 다운로드·업로드 속도를 실시간으로 제한하는 앱이다. 설정은 Wi‑Fi 이름마다 따로 기억한다.

<img src="docs/ui.png" width="320" alt="속도 제한 창">

## 기능

- 슬라이더로 다운로드·업로드 상한을 100Kbps~200Mbps 사이에서 조절한다. 재연결 없이 적용된다.
- Wi‑Fi마다 켜짐 여부와 속도를 저장하고, 그 Wi‑Fi에 연결되면 자동으로 적용한다. 처음 보는 Wi‑Fi는 제한하지 않는다.
- 창 위쪽의 Wi‑Fi 이름을 누르면 저장된 다른 Wi‑Fi를 고르거나, 아직 연결하지 않은 Wi‑Fi를 이름으로 추가해 미리 설정할 수 있다.
- 한국어와 영어를 지원한다. 기본은 시스템 언어이고 창 아래의 지구본 메뉴에서 바꾼다.
- 현재 사용 중인 속도를 1초마다 보여 준다.
- 앱을 종료하면 제한이 풀린다. 앱이 비정상 종료돼도 약 15초 뒤에 풀린다.

## 설치

```sh
brew install scbang/tap/wifi-throttle
wifi-throttle setup
```

`setup`은 앱과 관리자 권한으로 도는 데몬을 설치하며 암호를 묻는다. `brew upgrade` 뒤에도 한 번 더 실행한다. 지울 때는 `wifi-throttle remove`를 먼저 실행하고 `brew uninstall wifi-throttle`을 한다.

### 소스에서 설치

macOS 14 이상과 Xcode Command Line Tools가 필요하다.

```sh
./build.sh            # 빌드와 테스트
./build.sh --install  # 설치까지. 관리자 암호를 묻는다
```

앱 이름·번들 ID 같은 값을 바꾸려면 설치 전에 설정 파일을 만든다. 없으면 `config.example`의 값을 쓴다. `config.local`은 git에 올라가지 않는다.

```sh
cp config.example config.local
```

이미 설치한 뒤에 이 값을 바꾸려면 먼저 제거한다. Wi‑Fi 이름과 속도는 소스가 아니라 앱의 사용자 설정(UserDefaults)에 저장된다.

Wi‑Fi 이름을 읽으려면 위치 서비스 권한을 허용해야 한다. 제거는 `./build/wifi-throttle.sh remove`로 한다.

## 동작 방식

메뉴바 앱은 일반 사용자 권한으로 돌면서 원하는 속도를 상태 파일에 쓴다. 루트 LaunchDaemon이 그 파일의 소유자·형식·범위·갱신 시각을 검사한 뒤 `dnctl` 파이프와 전용 `pf` 앵커로 제한을 건다.

## 한계

- 이 Mac의 트래픽만 제한한다. 같은 Wi‑Fi의 다른 기기에는 영향이 없다.
- Wi‑Fi 인터페이스를 지나는 모든 트래픽이 대상이라 VPN과 로컬 네트워크 통신도 함께 느려진다.

## 버전과 릴리스

버전은 `templates/Info.plist`에 적는다. 새 버전을 낼 때는 이 값을 올리고 `CHANGELOG.md`에 같은 버전의 항목을 쓴다. `main`에 올라가 CI를 통과하면 태그와 GitHub Release가 자동으로 만들어진다.

## 라이선스

[MIT](LICENSE)
