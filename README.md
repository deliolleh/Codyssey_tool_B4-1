# B4-1 요구사항 수행 내역서

컴퓨터가 알아서 자기 상태를 점검하게 만들기 (Linux)

## 요약

| 항목 | 내용 |
|---|---|
| 실습 환경 | macOS(Apple Silicon)의 multipass VM `agent` — Ubuntu 22.04.5 LTS, aarch64, CPU 2 · 메모리 4GB · 디스크 15GB |
| 제공 앱 | `agent-app-linux-arm64` (arm64 빌드) |
| 결과물 | 리눅스 환경 설정(SSH·방화벽·계정·권한·환경 변수·cron) + [`bin/monitor.sh`](bin/monitor.sh) |
| 검증 방법 | [`check.sh`](check.sh)가 맥에서 SSH로 VM에 접속해 섹션별 수용 기준을 검사하고, 출력 원문을 그대로 증거로 남김 |
| 최종 검증 | 2026-12-24 17:53 ~ 17:54 — **46개 검사 전부 PASS** |
| 증거 | 스크린샷과 같은 실행의 출력 원문: [`docs/evidence/`](docs/evidence/) |
| 시연 화면 | [`docs/발표.html`](docs/발표.html) — `demo.sh`와 나란히 띄우는 해설 화면. 시연 단계마다 그림이 자동 재생되고, Chrome·Safari에 열어 두면 `demo.sh`가 장면을 함께 넘긴다(내려받아 브라우저로 열기, 오프라인 동작) |

### 명세 요구 → 적용 → 증거

| 명세 | 적용 | 증거 |
|---|---|---|
| ① SSH 포트 20022, Root 원격 접속 차단 | `Port 20022`, `PermitRootLogin no` | [1-ssh](#1-ssh-설정) |
| ② 방화벽 활성, 20022/tcp·15034/tcp만 허용 | UFW, 기본 인바운드 차단 + 두 포트만 허용 | [2-firewall](#2-방화벽-ufw) |
| ③ 계정 agent-admin/dev/test, 그룹 agent-common/core | 역할별 보조 그룹 | [3-accounts](#3-계정그룹) |
| ④ 공유·보안 디렉토리 권한(ACL 포함) | 소유자 root + setgid + 기본 ACL | [4-dirs](#4-디렉토리-구조권한) |
| ⑤ 앱 Boot 5단계 [OK], Agent READY | agent-admin이 tmux 세션에서 실행 | [5-app](#5-애플리케이션-실행-환경) |
| ⑥ monitor.sh 실행 결과 | 프로세스·포트 → 방화벽 → 자원 → 로그 | [6-monitor](#6-monitorsh) |
| ⑦ monitor.log 누적 기록 | 매분 한 줄, 10MB 초과 시 회전(최대 10개) | [6-log](#6-monitorsh) |
| ⑧ crontab 매분 실행, 1분 후 로그 증가 | agent-admin의 crontab | [7-cron](#7-자동-실행-cron) |

### 저장소 구성

| 경로 | 내용 |
|---|---|
| [`bin/monitor.sh`](bin/monitor.sh) | 결과물: 시스템 관제 스크립트 (VM의 `/opt/agent-app/bin/monitor.sh`로 배포) |
| [`check.sh`](check.sh) · [`check/`](check/) | 수용 기준 검사 — 맥에서 SSH로 VM을 검사, 결과 원문을 `evidence/`에 저장 |
| [`demo.sh`](demo.sh) | 시연 스크립트 — 단계마다 명령을 보여주고 Enter로 실행. `--auto`(리허설), `--no-sync`(화면 연동 끄기) |
| [`docs/발표.html`](docs/발표.html) | 시연 해설 화면 — 터미널(`demo.sh`) 옆에 띄우면 단계에 맞춰 함께 넘어감 |
| [`docs/evidence/`](docs/evidence/) | 증거: 스크린샷 + 같은 실행의 출력 원문 |

---

## 0. 실습 환경

```bash
# [Mac] VM 생성
multipass launch 22.04 --name agent --cpus 2 --memory 4G --disk 15G
```

- 메모리를 4GB로 지정한 이유: 기본 1GB면 MEM 임계값(10%)을 늘 넘기기 때문
- SSH 포트를 바꾼 뒤에는 multipass의 기본 통로(22번 SSH)가 끊기므로, 이후 모든 작업은 맥에서 `ssh -p 20022`로 진행

![0-env](docs/evidence/0-env.png)

---

## 1. SSH 설정

```bash
sudo cp -p /etc/ssh/sshd_config /etc/ssh/sshd_config.orig   # 백업
# 22와 20022를 함께 연 상태에서 20022 접속·sudo를 확인한 뒤 22를 제거(잠김 방지)
sudo sshd -t && sudo systemctl restart ssh
```

최종 설정(원본 대비 변경분):

```diff
- #Port 22
+ Port 20022
- #PermitRootLogin prohibit-password
+ PermitRootLogin no
```

| 선택 | 이유 |
|---|---|
| `PermitRootLogin no` (`prohibit-password`가 아님) | 키 로그인까지 포함해 root 직접 접속을 모두 막음. root 권한은 일반 계정으로 접속한 뒤 `sudo`로 사용 |
| 포트 전환 순서: 추가 → 확인 → 제거 | 새 통로를 확인하기 전까지 기존 통로를 유지해 원격 접속이 끊기지 않게 함 |
| 파일 확인 대신 `sshd -T`로 확인 | 파일 내용이 아니라 **실제로 적용된 값**을 봄(다른 설정 파일이 덮어쓸 수 있으므로) |

![1-ssh](docs/evidence/1-ssh.png)

---

## 2. 방화벽 (UFW)

```bash
sudo ufw default deny incoming
sudo ufw default allow outgoing
sudo ufw allow from 192.168.252.0/24 to any port 20022 proto tcp
sudo ufw allow 15034/tcp
sudo ufw --force enable      # 20022 리슨을 확인한 뒤에 켬
```

| 선택 | 이유 |
|---|---|
| 도구: **UFW** (firewalld 대신) | 둘 다 커널 방화벽(netfilter) 규칙을 만드는 관리 도구. UFW는 Ubuntu에 기본 설치돼 있고 규칙을 한 줄씩 쌓는 방식이라 "두 포트만 허용"에 맞음. firewalld의 존(zone)·runtime/permanent 구분은 출발지별로 규칙을 크게 나눌 때 유용하지만 이 과제에는 필요 없음 |
| 20022는 `192.168.252.0/24`(맥 내부 가상 네트워크)에서만 허용 | VM과 이를 감싸는 맥을 한 컴퓨터로 보고, 관리 통로(SSH)는 그 안쪽에서만 열어 둠. 명세보다 엄격한 쪽 |
| 아웃바운드는 기본 허용 | 명세는 인바운드만 지정. VM이 맥 내부 네트워크에만 있어 아웃바운드 통제의 효과보다 비용이 큼 |

"허용하지 않은 포트는 막힌다"는 것은 규칙 목록이 아니라 **실제 접속**으로 확인했습니다(2026-11-30). 임시 리스너(8080, 15034)를 띄우고 맥에서 접속해 보니, 방화벽을 켜기 전에는 셋 다 접속됐고 켠 뒤에는 20022·15034만 접속되고 **8080은 시간 초과**가 났습니다. 재부팅 후에도 `Status: active`가 유지됐습니다.

![2-firewall](docs/evidence/2-firewall.png)

---

## 3. 계정·그룹

```bash
sudo groupadd agent-common && sudo groupadd agent-core
sudo useradd -m -s /bin/bash agent-admin    # agent-dev, agent-test도 같은 방식
sudo usermod -aG agent-common,agent-core agent-admin
sudo usermod -aG agent-common,agent-core agent-dev
sudo usermod -aG agent-common agent-test
```

| 계정 | 명세의 역할 | 그룹 | 할 수 있는 것 | 못 하는 것 |
|---|---|---|---|---|
| agent-admin | 운영/관리, cron 실행자 | common, core | 앱 실행, crontab으로 monitor.sh 매분 실행, 로그 읽기·쓰기, `sudo ufw status` 한 명령 | monitor.sh 수정(파일 그룹 권한 `r-x`) |
| agent-dev | 개발/운영, monitor.sh 작성자 | common, core | monitor.sh 작성·수정(`bin`과 스크립트의 소유자), 키·로그 접근 | sudo, 자동 실행 |
| agent-test | QA/테스트 | common | 업로드 폴더 읽기·쓰기 | 키·로그·스크립트·`AGENT_*` 환경 변수 |

분리 기준은 **역할에 필요한 것만 준다**(최소 권한)입니다. 테스트 역할은 업로드 파일만 다루면 되므로 핵심 그룹(agent-core)에서 뺐고, 스크립트는 작성자(agent-dev)와 실행자(agent-admin)를 나눴습니다.

sudo 규칙(`/etc/sudoers.d/agent-admin-ufw`, `visudo -cf` 검사를 통과한 것만 설치):

```
agent-admin ALL=(root) NOPASSWD: /usr/sbin/ufw status
```

| 선택 | 이유 |
|---|---|
| agent-admin에게 `ufw status` **한 명령만** sudo 허용 | monitor.sh의 방화벽 점검에 root 권한이 필요함. sudo를 통째로 주지 않고 필요한 명령만 허용(최소 권한) |
| agent 계정 3개는 비밀번호·SSH 키 없음 | 명세가 이 계정들의 원격 접속을 요구하지 않으므로 들어오는 문을 최소로 둠 |

![3-accounts](docs/evidence/3-accounts.png)

---

## 4. 디렉토리 구조·권한

| 경로 | 소유자:그룹 | 권한 | 정책 |
|---|---|---|---|
| `/opt/agent-app` (`$AGENT_HOME`) | root:agent-common | 750 | 공통 그룹만 통과 |
| `upload_files` | root:agent-common | 2770 + ACL | **공유**: agent-common 읽기·쓰기 |
| `api_keys` | root:agent-core | 2770 + ACL | **보안**: agent-core만 |
| `/var/log/agent-app` | root:agent-core | 2770 + ACL | **보안**: agent-core만 |
| `bin` | agent-dev:agent-core | 2750 | dev만 작성, core는 실행 |
| `api_keys/t_secret.key` | root:agent-core | 640 | 앱은 읽기만, 변경은 root만 |

```bash
sudo chmod 2770 /opt/agent-app/upload_files                     # 2 = setgid
sudo setfacl -m g:agent-common:rwx -m d:g:agent-common:rwx /opt/agent-app/upload_files
sudo setfacl -m g:agent-core:rwx   -m d:g:agent-core:rwx   /opt/agent-app/api_keys /var/log/agent-app
```

| 선택 | 이유 |
|---|---|
| `AGENT_HOME=/opt/agent-app` (명세 예시 `/home/agent-admin/agent-app`과 다름) | Ubuntu 22.04는 홈 폴더를 750으로 만들기 때문에, 예시 경로를 쓰면 agent-dev와 agent-test가 `/home/agent-admin`을 통과하지 못해 정책이 동작하지 않음 |
| 모드 비트 + setgid + 기본 ACL 조합 | setgid는 새 파일의 **그룹**을, 기본 ACL은 새 파일의 **그룹 쓰기 권한**을 물려줌. 그래서 한 계정이 만든 로그 파일에 다른 계정도 쓸 수 있음. 기본 구조는 `ls -l`만으로도 보임 |
| 폴더 소유자 = root | 개인 계정이 혼자 `chmod`로 정책을 바꾸지 못하게 함 |

계정별로 실제 읽기·쓰기·거부를 시험한 17건이 모두 PASS였습니다(2026-12-04). 예를 들어 agent-test가 업로드 폴더에 쓰기는 되지만 `api_keys`는 목록 조회부터 거부되고, agent-admin이 만든 로그에 agent-dev가 이어 쓸 수 있습니다.

![4-dirs](docs/evidence/4-dirs.png)

---

## 5. 애플리케이션 실행 환경

환경 변수의 값은 `/opt/agent-app/agent-app.env`(root:agent-core 640) 한 곳에 둡니다.

```
AGENT_HOME=/opt/agent-app
AGENT_PORT=15034
AGENT_UPLOAD_DIR=/opt/agent-app/upload_files
AGENT_KEY_PATH=/opt/agent-app/api_keys
AGENT_LOG_DIR=/var/log/agent-app
```

로그인할 때 적용하는 `/etc/profile.d/agent-app.sh`:

```bash
ENV_FILE=/opt/agent-app/agent-app.env
[ -r "$ENV_FILE" ] && { set -a; . "$ENV_FILE"; set +a; }
unset ENV_FILE
```

```bash
# 키 파일(정확히 한 줄)
printf '%s\n' agent_api_key_test | sudo tee /opt/agent-app/api_keys/t_secret.key
# 앱 실행: agent-admin, 터미널을 닫아도 계속 돌도록 tmux 세션에서.
# 화면 출력의 처음 40줄(Boot 5단계)은 boot.log에 남긴다 — tmux 화면 기록은 2,000줄을 넘으면 밀려나기 때문
sudo -iu agent-admin tmux new-session -d -s agent -x 120 -y 50
sudo -iu agent-admin tmux pipe-pane -t agent "head -n 40 > /var/log/agent-app/boot.log"
sudo -iu agent-admin tmux send-keys -t agent /opt/agent-app/app/agent-app-linux-arm64 Enter
```

| 선택 | 이유 |
|---|---|
| 값은 env 파일 한 곳, 로그인 시 읽을 수 있는 계정만 적용 | 값을 한 곳에서 관리함. agent-core(admin·dev)에만 적용되고 agent-test는 조용히 건너뜀. cron은 로그인 설정을 읽지 않으므로 monitor.sh도 같은 파일을 직접 읽음 |
| 실행 계정 agent-admin | 운영·관리 역할이고, agent-core 소속이라 키를 읽고 로그를 쓸 수 있음 |
| tmux 세션 | 명세의 "Ctrl+C로 종료" 방식과 가깝고, Boot 화면이 세션에 남음 |

### 명세와 제공 앱의 차이 (앱 출력에 맞춤)

명세의 성공 기준인 "Boot 5단계 [OK]"를 충족하려면 앱이 요구하는 값에 맞춰야 했습니다.

| 항목 | 명세 | 앱이 Boot에서 요구한 것 | 적용 |
|---|---|---|---|
| `AGENT_KEY_PATH` | `$AGENT_HOME/api_keys/t_secret.key`(파일) | `[2/5] Key Path Mismatch. Expected: /opt/agent-app/api_keys` | 폴더 경로로 설정 |
| 키 파일 이름 | `t_secret.key` | `[3/5] Missing File: secret.key` | `t_secret.key`는 그대로 두고 `secret.key -> t_secret.key` 심볼릭 링크 추가(내용은 한 파일) |

참고로 `agent_api_key_test`는 명세가 준 공용 테스트 값이며 실제 자격증명이 아닙니다.

![5-app](docs/evidence/5-app.png)

---

## 6. monitor.sh

소스는 [`bin/monitor.sh`](bin/monitor.sh)이고, `/opt/agent-app/bin/monitor.sh`(agent-dev:agent-core 750)로 배포했습니다.

```bash
# [Mac] 저장소의 원본을 VM으로 복사한 뒤, 소유자·그룹·권한을 정해 설치
scp -P 20022 bin/monitor.sh ubuntu@192.168.252.2:/tmp/
sudo install -o agent-dev -g agent-core -m 0750 /tmp/monitor.sh /opt/agent-app/bin/monitor.sh
sudo bash -n /opt/agent-app/bin/monitor.sh    # 문법 검사
```

| 단계 | 동작 | 실패 시 |
|---|---|---|
| Health Check | `agent-app-linux` 프로세스, 15034 LISTEN | **exit 1** (둘을 따로 검사) |
| Status Check | `sudo -n /usr/sbin/ufw status`로 방화벽 확인 | `[WARNING]`만 출력하고 계속 |
| Resource | CPU(`/proc/stat` 1초 간격 두 번), MEM((MemTotal−MemAvailable)/MemTotal), DISK(`df -P /`) | 임계값(CPU>20, MEM>10, DISK>80) 초과 시 `[WARNING]` |
| Log | `monitor.log`에 정상 줄 1줄 추가, `[ERROR]`·`[WARNING]` 줄도 같은 파일에 기록 | 10MB를 넘으면 회전(`monitor.log` + `.1`~`.9`, 최대 10개) |

Health Check가 실패하면 그 자리에서 `[ERROR]`를 남기고 **exit 1로 종료**합니다. 프로세스와 포트를 따로 검사해서, 어느 쪽이 문제인지 오류 문장이 다릅니다([`bin/monitor.sh`](bin/monitor.sh) 90~103줄 발췌, 주석은 설명용으로 덧붙임).

```bash
app_pids=$(pgrep -x "$APP_NAME" | tr '\n' ' ')
if [ -z "$app_pids" ]; then                     # ① 앱 프로세스 없음
    echo "Checking process '$APP_NAME'... [FAIL]"
    event ERROR "process '$APP_NAME' is not running"
    exit 1                                      # 여기서 종료
fi

listen=$(ss -tlnH "sport = :$AGENT_PORT")
if [[ "$listen" != *LISTEN* ]]; then            # ② 포트가 안 열림
    echo "Checking port $AGENT_PORT... [FAIL]"
    event ERROR "port $AGENT_PORT is not in LISTEN state"
    exit 1
fi
```

`event`는 같은 줄을 화면과 monitor.log에 함께 남기는 함수입니다. exit 1로 끝나면 그 뒤의 방화벽·자원 측정과 정상 줄 기록은 실행되지 않습니다.

반면 방화벽 상태를 알 수 없거나 자원이 기준을 넘으면 `[WARNING]`만 남기고 계속합니다. 앱이 죽으면 측정할 의미가 없지만, 방화벽·자원 문제는 서비스가 돌고 있는 상태라 기록을 이어 가는 편이 원인 추적에 낫기 때문입니다. exit 1은 이 스크립트를 부른 쪽(사람, cron, 다른 도구)에게 "실패"를 알리는 신호입니다. 실제로 이렇게 멈추는지는 아래 "경고와 실패 동작" 시험 표에서 확인했습니다.

| 선택 | 이유 |
|---|---|
| 경고·오류도 monitor.log에 기록 | 장애가 난 시각이 로그에 남음. 통계를 낼 때는 정상 줄 형식만 걸러 읽으면 됨 |
| 로그 회전을 스크립트에 내장 | 매분 실행 때마다 크기를 검사하므로, 회전이 monitor.sh 실행 결과에 그대로 보임 |
| 소수 비교는 awk | Bash의 비교 연산은 정수만 다룸 |

명령 선택:

| 확인 | 쓴 명령 | 대신 쓰지 않은 것과 이유 |
|---|---|---|
| 프로세스 | `pgrep -x agent-app-linux` | `ps aux \| grep …`은 grep 자신이 결과에 섞이고 이름 일부만 맞아도 걸림. `-x`는 정확히 같은 이름만. 커널은 프로세스 이름을 15자로 잘라 보관해서 `agent-app-linux-arm64` → `agent-app-linux` |
| 포트 | `ss -tlnH "sport = :15034"` | `netstat`은 net-tools 패키지라 Ubuntu 22.04에 기본 설치돼 있지 않음(이 VM에도 없음). `ss`는 기본 설치이고, 필터로 그 포트의 LISTEN 소켓만 조회 |
| CPU | `/proc/stat`을 1초 간격으로 두 번 읽음 | `top`은 대화형이고 첫 화면 값이 부정확할 수 있음. 두 시점의 누적 시간 차이로 그 1초의 사용률을 계산 |
| 메모리 | `(MemTotal − MemAvailable) / MemTotal` | `MemFree`(완전히 빈 메모리)로 계산하면 캐시까지 사용 중으로 잡혀 실제보다 높게 나옴. `MemAvailable`은 캐시처럼 바로 비울 수 있는 메모리를 쓸 수 있는 것으로 침 |
| 디스크 | `df -P /` | `-P`(POSIX 형식)는 장치 이름이 길어도 한 줄로 출력되어 다섯 번째 칸(Use%)을 안정적으로 읽음 |
| 방화벽 | `sudo -n /usr/sbin/ufw status` | `-n`은 비밀번호를 묻지 않고 바로 실패(cron에는 입력할 사람이 없음). sudoers에 이 경로·인자만 허용 |

실행 결과(⑥):

![6-monitor](docs/evidence/6-monitor.png)

monitor.log 누적 기록(⑦):

![6-log](docs/evidence/6-log.png)

경고와 실패 동작은 상태를 일부러 바꿔서 시험했습니다(2026-12-07).

| 시험 | 결과 |
|---|---|
| 앱 프로세스 없음 | `[ERROR] process 'agent-app-linux' is not running`, exit 1 |
| 같은 이름의 가짜 프로세스(포트 없음) | `[ERROR] port 15034 is not in LISTEN state`, exit 1 |
| CPU 부하(`yes` 2개) | 100.0% → `[WARNING] CPU threshold exceeded` |
| 경계값 | 20·10.0·80과 같으면 경고 없음, 20.1·10.1·81이면 경고 |
| 10MB 파일 + `.1`~`.9` | `[INFO] monitor.log rotated`, 가장 오래된 파일 삭제, 총 10개 유지 |
| agent-dev 실행 | 방화벽은 `[WARNING] status unknown`(sudo 규칙대로), 나머지 정상 |
| agent-test 실행 | `Permission denied`(읽기·실행 모두 거부) |

---

## 7. 자동 실행 (cron)

agent-admin의 crontab:

```
* * * * * /opt/agent-app/bin/monitor.sh >/dev/null 2>>/var/log/agent-app/cron-error.log
```

| 선택 | 이유 |
|---|---|
| 화면 출력은 버리고 오류(stderr)만 `cron-error.log`에 | 정상 기록은 monitor.log에 남음. 로그를 열기 전에 실패하는 경우(env 파일, 권한)에도 흔적이 남음. 파일이 0바이트면 실패가 없었다는 뜻 |
| root가 아닌 agent-admin의 crontab | 명세 지정. monitor.sh는 root 권한 없이 동작하도록 설계함 |

crontab 줄의 출력 방향 표기:

| 표기 | 뜻 | 이 과제에서 |
|---|---|---|
| `>` | 파일을 **비우고 새로** 쓴다(덮어쓰기). `>`만 쓰면 표준 출력(1번)이 대상 | `>/dev/null`: 화면 출력을 버림(`/dev/null`은 쓰면 사라지는 특수 파일). 앱의 `boot.log`도 `>`라서 앱을 띄울 때마다 **이번 시작의 기록만** 남음 |
| `>>` | 파일 **끝에 이어서** 쓴다(추가) | |
| `2>>` | 표준 오류(2번)를 이어서 쓴다 | `2>>cron-error.log`: 매분 실행의 오류가 지워지지 않고 쌓임 |

"매분 자동 실행"은 cron 자체의 실행 기록(journal)과 로그 증가를 맞춰 보는 방식으로 확인했습니다. cron이 monitor.sh를 실행한 시각마다 **10초 안에** monitor.log에 정상 줄이 생겼습니다. 이 기준은 시연·검사 중에 monitor.sh를 직접 실행해 생긴 줄을 cron 실행과 구분하기 위한 것입니다.

![7-cron](docs/evidence/7-cron.png)

---

## 로그 관리: 회전 방식과 급증 대응

### 회전 방식: 스크립트 내장 vs logrotate

명세는 monitor.log를 "최대 10MB/10개 파일 유지(방법 자유: logrotate 사용 또는 스크립트 로직 구현)"로 정했습니다. 이 과제는 **스크립트 로직**을 골랐습니다.

| | 스크립트 내장 (채택) | logrotate |
|---|---|---|
| 크기를 검사하는 때 | monitor.sh가 실행될 때마다, 즉 **매분** | logrotate가 실행될 때. Ubuntu 기본은 하루 한 번(`logrotate.timer`)이라, 그사이에는 10MB를 넘어 커질 수 있음 → 자주 검사하려면 별도 실행 주기가 필요 |
| 설정 위치 | 스크립트 상수 `LOG_MAX_BYTES`, `LOG_KEEP` | `/etc/logrotate.d/` 아래 설정 파일 |
| 회전 확인 | monitor.sh 출력과 로그에 `[INFO] monitor.log rotated` | `/var/lib/logrotate/status`, `logrotate -d`(시험 실행) |
| 압축·날짜 기준 보존 | 직접 구현해야 함 | `compress`, `maxage` 같은 옵션 한 줄 |
| 여러 로그를 함께 관리 | 대상마다 로직 추가 | 한 설정 블록에 파일을 나열 |

스크립트를 고른 이유는 두 가지입니다. ① monitor.sh가 매분 실행되므로 10MB 기준을 실행마다 지킬 수 있고, ② 회전 결과가 monitor.sh 실행 결과에 그대로 보여 검증하기 쉽습니다. 같은 정책을 logrotate로 쓰면 아래와 같습니다(**참고용, 적용하지 않음**).

```
/var/log/agent-app/monitor.log {
    size 10M
    rotate 9                          # monitor.log + 회전본 9개 = 10개
    missingok
    notifempty
    create 0660 agent-admin agent-core
    su agent-admin agent-core         # 로그 폴더가 root 전용이 아니라(2770) 실행 계정을 지정
}
```

VM에서 시험 실행(`logrotate -d`, 아무것도 바꾸지 않음)으로 확인했습니다(2026-12-22). `su` 줄이 없으면 "parent directory has insecure permissions"로 회전을 건너뛰고, 있으면 agent-admin(uid 1001)·agent-core(gid 1002)로 전환해 처리합니다. 설정 파일은 root 소유, 그룹·기타 쓰기 금지(0644)여야 읽힙니다. 회전 타이머는 `logrotate.timer`의 `OnCalendar=daily`입니다.

알려진 한계: monitor.log만 회전하고 `cron-error.log`는 회전하지 않습니다. 평소 0바이트이고 monitor.sh가 로그를 열기도 전에 실패할 때만 늘어나지만, 그 실패가 계속되면 계속 커집니다. logrotate를 쓴다면 위 블록에 함께 넣어 관리할 수 있습니다.

### 로그가 급증할 때

| 단계 | 할 일 |
|---|---|
| 감지 | monitor.sh가 디스크 사용률 80% 초과 시 `[WARNING] DISK threshold exceeded`를 남김. 어떤 로그가 커졌는지는 `sudo du -sh /var/log/agent-app`, `sudo ls -lS /var/log/agent-app` |
| 단기: 공간 확보 | 먼저 원인 확인(같은 ERROR가 반복되는지 등). 오래된 회전본(`.9` 쪽)부터 삭제. **쓰고 있는 파일은 `rm` 대신 `: > 파일`로 비움**: `rm`으로 지우면 그 파일을 열고 있는 프로세스가 계속 붙잡고 있어 디스크 공간이 돌아오지 않음. VM에서 200MB 파일을 열어 둔 채 시험(2026-12-22): `rm` 뒤 여유 공간 변화 없음(`/proc/<pid>/fd`에 `(deleted)`로 남음), 프로세스 종료 뒤에야 200MB 회복. `: >`는 즉시 회복 |
| 중기: 재발 방지 | 반복 오류의 원인 수정, 회전 기준·보관 개수 조정, 날짜 기준 압축·삭제(명세 보너스 2: 7일 지나면 압축, 30일 지나면 삭제) 도입 |

이 구조에서 monitor.log는 회전 때문에 최대 약 100MB(10MB × 10개)를 넘지 않습니다. 앱 자신의 로그(`agent_app.log`)는 앱이 약 1MB마다 회전하고 회전본 3개를 유지합니다(관찰: `.1`~`.3`이 각각 약 1MB).

## 검증 방법과 재현

```bash
./check.sh              # 전체 검사 → evidence/<섹션>.txt
./check.sh 1-ssh 7-cron # 일부 섹션만
check/capture.sh        # (맥 전용) Terminal 창에서 검사를 실행하고 출력 영역만 스크린샷
```

- 검사는 조회만 합니다. 예외는 monitor.sh를 1회 실행하는 것(⑥ 증거)뿐입니다.
- 상태를 바꿔야 하는 시험(허용하지 않은 포트 차단, Ctrl+C 종료, 실패 시 exit 1, 방화벽 비활성 경고, 10MB 회전)은 자동 검사에 넣지 않았습니다. 위 각 절에 적은 날짜의 시험 기록으로 대신합니다.
- 검사 스크립트는 구현 과정과 분리된 검토를 한 번 거쳤습니다. 이때 발견된 판정 오류(반복문이 마지막 항목만 판정하던 문제 등)를 고친 뒤 최종 검증을 했습니다. 이후 운영 중에 찾은 5-5 판정 오류도 고쳤습니다(아래 "운영 중 관찰한 것").
- 스크린샷은 Terminal 창 자체를 캡처한 뒤(`screencapture -l`) 출력 영역만 잘라냅니다. 처음에는 화면 좌표로 캡처했는데, 그 위를 덮은 다른 앱 창이 찍힌 적이 있어 바꿨습니다.

## 운영 중 관찰한 것

| 관찰 | 원인과 대응 |
|---|---|
| 맥에서 15034로 여러 번 접속 시험을 하자, 이후 접속이 차단된 것처럼 보임 | 방화벽 문제가 아님. 제공 앱이 들어온 연결을 받아 주지 않고 대기열 크기가 1이라, 시험 연결이 대기열을 채운 것(`ss`에서 Recv-Q 2 > backlog 1로 확인). 앱을 재시작해 복구했고, 이후 15034 허용 여부는 UFW 규칙으로 판정 |
| 15:13·15:14분 cron 실행이 15:15:04~06에 몰려서 실행됨 | VM이 잠시 멈췄다 깨어나면서 cron이 놓친 실행을 따라잡은 것(journal로 확인). 그래서 cron 검사는 로그 줄 수가 아니라 cron 실행 기록을 기준으로 함 |
| VM을 재부팅해 앱이 꺼졌는데 5-5(Boot 5단계)가 PASS | boot.log는 마지막으로 앱을 띄웠을 때의 기록이라 READY가 남아 있었음. 지금 실행 중인 앱의 tmux 세션이 만들어진 뒤에 쓰인 boot.log인지도 확인하도록 고침 |
| 위 수정 뒤, 정상인데 5-5가 FAIL | 처음에는 앱 시작 시각을 `ps`의 실행 시간으로 계산했는데, VM이 잠시 멈추면 실행 시간은 멈추고 시계만 앞으로 맞춰져 시작 시각이 15분 늦게 계산됨. 둘 다 그 순간의 시계로 기록되는 tmux 세션 생성 시각과 boot.log 수정 시각을 비교하도록 바꿈 |
| 검사를 실행하는 ubuntu 계정이 `/opt/agent-app`에 들어가지 못함 | 정책대로의 결과. ubuntu는 agent-common이 아니므로 "기타 사용자"로서 거부됨. 검사에서는 조회 명령에만 `sudo` 사용 |
