#!/bin/bash
# B4-1 시연 스크립트 — 맥에서 실행. 단계마다 명령을 먼저 보여주고 Enter를 누르면 VM에서 실행한다.
# 사용: ./demo.sh             (단계마다 Enter 대기)
#       ./demo.sh --auto      (대기 없이 끝까지 — 리허설·점검용)
#       ./demo.sh --no-sync   (브라우저의 docs/발표.html 장면을 함께 넘기지 않음)
#       ./demo.sh --from N    (N번 단계부터 시작. [0] 사전 조건 점검은 항상 실행)
# 진행 중: Enter 실행·다음, s 이번 단계 건너뛰기, q 시연 끝내기 (Ctrl+C도 가능)
# 함께 넘기기: Chrome 또는 Safari에 docs/발표.html이 열려 있으면, 단계마다 그 탭의 장면(#번호)도 바꾼다.
#   실행 결과는 docs/.live/live.js(git 제외)에 남기고, 발표 화면이 그것을 읽어 터미널과 같은 값으로 그린다.
#              처음 한 번 macOS가 "터미널이 브라우저를 제어" 허용을 물을 수 있다(리허설 때 허용). 실패해도 시연은 계속된다.
# 실시간 실행이 실패한 단계는 docs/evidence/<섹션>.txt(저장된 증거)를 대신 보여준다.
# 주의: 맥에서 15034로 접속 시험을 하지 않는다(앱이 연결을 받지 않아 대기열이 차면 앱 재시작 필요).
cd "$(dirname "$0")" || exit 1
VM_HOST=192.168.252.2
KEY="$HOME/.ssh/b4-1_agent"
SSH=(ssh -n -i "$KEY" -o IdentitiesOnly=yes -o ConnectTimeout=5 -p 20022 "ubuntu@$VM_HOST")   # -n: 키보드 입력을 원격으로 가로채지 않음
AUTO=0; SYNC=1
FROM=0
while [ $# -gt 0 ]; do
    case $1 in
        --auto) AUTO=1 ;;
        --no-sync) SYNC=0 ;;
        --from) FROM=${2:-0}; shift ;;
        --from=*) FROM=${1#--from=} ;;
    esac
    shift
done
case $FROM in ''|*[!0-9]*) echo "--from 뒤에는 단계 번호(숫자)를 적는다. 예: ./demo.sh --from 3"; exit 1 ;; esac
B=$'\e[1m'; D=$'\e[2m'; G=$'\e[32m'; Y=$'\e[33m'; R=$'\e[31m'; N=$'\e[0m'
n=0

# 브라우저에 열린 발표.html의 장면을 바꾼다(주소의 #만 바꾸므로 페이지를 다시 불러오지 않음)
scene_sync() {
    [ $SYNC -eq 1 ] || return 0
    [ -n "$SYNC_PID" ] && wait "$SYNC_PID" 2>/dev/null   # 이전 신호가 끝난 뒤 보낸다(순서 보장)
    osascript - "$1" >/dev/null 2>&1 <<'OSA' &
on run argv
  set scene to item 1 of argv
  set names to {"%EB%B0%9C%ED%91%9C.html", "%E1%84%87%E1%85%A1%E1%86%AF%E1%84%91%E1%85%AD.html"}  -- macOS 파일 주소는 한글을 자모 분리형(NFD)으로 쓰기도 한다
  if application "Google Chrome" is running then
    tell application "Google Chrome"
      repeat with w in windows
        repeat with t in tabs of w
          set u to URL of t
          repeat with nm in names
            if u contains nm then
              set AppleScript's text item delimiters to "#"
              set base to text item 1 of u
              set AppleScript's text item delimiters to ""
              set URL of t to base & "#" & scene
              return
            end if
          end repeat
        end repeat
      end repeat
    end tell
  end if
  if application "Safari" is running then
    tell application "Safari"
      repeat with w in windows
        repeat with t in tabs of w
          set u to URL of t
          repeat with nm in names
            if u contains nm then
              set AppleScript's text item delimiters to "#"
              set base to text item 1 of u
              set AppleScript's text item delimiters to ""
              set URL of t to base & "#" & scene
              return
            end if
          end repeat
        end repeat
      end repeat
    end tell
  end if
end run
OSA
    SYNC_PID=$!
}

# 단계별 실행 결과를 발표 화면에 넘긴다: docs/.live/live.js 에 base64로 덧붙이고 같은 장면을 다시 그리게 한다
LIVE_DIR=docs/.live; LIVE_JS=$LIVE_DIR/live.js
live_init() { mkdir -p "$LIVE_DIR" && printf 'window.LIVE={};\n' > "$LIVE_JS"; }
live_put() {   # live_put <장면> <출력 파일>
    printf 'LIVE["%s"]={at:"%s",b64:"%s"};\n' "$1" "$(date '+%m-%d %T')" "$(base64 < "$2" | tr -d '\n')" >> "$LIVE_JS"
    scene_sync "$1~$(date +%s)"
}

quit()  { echo; [ -n "$SYNC_PID" ] && wait "$SYNC_PID" 2>/dev/null; echo "${B}== 시연을 여기서 끝냅니다 ==${N}"; exit 0; }
trap 'echo; echo "${B}== 시연 중단(Ctrl+C) ==${N}"; exit 130' INT
# pause: 실행 전 대기. s를 누르면 1을 돌려주어 그 단계를 건너뛴다
pause() { [ $AUTO -eq 1 ] && return 0; local a; read -r -p "${D}  (Enter: 실행 · s: 건너뛰기 · q: 끝내기)${N} " a || quit
          case $a in q|Q) quit ;; s|S) echo "${D}  (건너뜀)${N}"; return 1 ;; esac; return 0; }
next()  { [ $AUTO -eq 1 ] && { echo; return; }; echo; local a; read -r -p "${D}  (Enter: 다음 단계 · q: 끝내기)${N} " a || quit
          case $a in q|Q) quit ;; esac; clear; }

# step <제목> <확인 포인트> <대체 증거 섹션> <VM 명령>
step() {
    local title=$1 point=$2 evid=$3 cmd=$4
    n=$((n+1)); [ "$n" -lt "$FROM" ] && return 0   # --from: 앞 단계는 조용히 넘김
    scene_sync "$n"
    echo "${B}[$n] $title${N}"
    echo "${Y}  확인 포인트: $point${N}"
    echo "${D}  \$ $cmd${N}"
    pause || { next; return 0; }
    local out; out=$(mktemp)
    "${SSH[@]}" "$cmd" 2>&1 | tee "$out"
    if [ "${PIPESTATUS[0]}" -eq 255 ]; then   # 255 = SSH 연결 실패(원격 명령의 실패는 시연 내용일 수 있으므로 대체하지 않음)
        echo "${R}  VM 연결 실패 → 저장된 증거(docs/evidence/$evid.txt)를 보여줍니다${N}"
        cat "docs/evidence/$evid.txt" 2>/dev/null || echo "${R}  저장된 증거도 없음${N}"
    else
        live_put "$n" "$out"
    fi
    rm -f "$out"
    next
}

# step_mac <제목> <확인 포인트> <맥 명령> — 외부(맥)에서 보는 단계
step_mac() {
    local title=$1 point=$2 cmd=$3
    n=$((n+1)); [ "$n" -lt "$FROM" ] && return 0
    scene_sync "$n"
    echo "${B}[$n] $title${N}"
    echo "${Y}  확인 포인트: $point${N}"
    echo "${D}  [Mac] \$ $cmd${N}"
    pause || { next; return 0; }
    local out; out=$(mktemp)
    bash -c "$cmd" </dev/null 2>&1 | tee "$out"
    live_put "$n" "$out"; rm -f "$out"
    next
}

clear
# @scene 0 | 사전 조건 점검 | VM에 접속되고 앱이 떠 있는지 먼저 확인 | nc -z -G 3 $VM_HOST 20022; pgrep -x agent-app-linux; ss -tlnH 'sport = :15034'
live_init
scene_sync 0
echo "${B}== B4-1 시연: 컴퓨터가 알아서 자기 상태를 점검하게 만들기 ==${N}"
echo
echo "${B}[0] 사전 조건 점검${N}"
ok=1
if nc -z -G 3 "$VM_HOST" 20022 </dev/null 2>/dev/null; then echo "${G}  ✔ VM SSH(20022) 접속 가능${N}"
else echo "${R}  ✘ VM에 접속 불가 → 'multipass start agent' 실행(약 3분 뒤 시간 초과 메시지는 무시) 후 다시 시작${N}"; ok=0; fi
if [ $ok -eq 1 ]; then
    if "${SSH[@]}" 'pgrep -x agent-app-linux >/dev/null && ss -tlnH "sport = :15034" | grep -q .'; then
        echo "${G}  ✔ 앱 실행 중, 15034 LISTEN${N}"
    else
        echo "${Y}  ! 앱이 꺼져 있음 → 시작합니다(tmux 세션 'agent', 실행 계정 agent-admin)${N}"
        # tmux 세션에서 실행하고, 화면 출력의 처음 40줄(Boot 5단계)은 boot.log에 남긴다(tmux 화면 기록은 한도를 넘으면 밀려나므로)
        "${SSH[@]}" 'sudo -iu agent-admin tmux kill-session -t agent 2>/dev/null; sudo -iu agent-admin tmux new-session -d -s agent -x 120 -y 50; sudo -iu agent-admin tmux pipe-pane -t agent "head -n 40 > /var/log/agent-app/boot.log"; sudo -iu agent-admin tmux send-keys -t agent /opt/agent-app/app/agent-app-linux-arm64 Enter; for i in $(seq 1 10); do ss -tlnH "sport = :15034" | grep -q . && break; sleep 1; done; ss -tlnH "sport = :15034"'
    fi
else
    echo "${Y}  VM 없이 진행하면 각 단계는 저장된 증거로 대체됩니다${N}"
fi
st=$(mktemp); echo "vm=$ok" > "$st"
[ $ok -eq 1 ] && "${SSH[@]}" 'pgrep -x agent-app-linux >/dev/null && ss -tlnH "sport = :15034" | grep -q . && echo app=1 || echo app=0' >> "$st"
live_put 0 "$st"; rm -f "$st"
next

step "실습 환경" \
     "Ubuntu 22.04, arm64 — 제공 앱도 arm64 빌드" 0-env \
     "grep PRETTY_NAME /etc/os-release; uname -m"

step "SSH: 포트 20022, root 원격 접속 차단" \
     "설정 파일에 적은 값 → sshd가 실제로 적용한 값(sshd -T) → 20022에서 LISTEN" 1-ssh \
     "echo '--- 설정 파일(/etc/ssh/sshd_config)에 적은 것:'; grep -nE '^(Port|PermitRootLogin)' /etc/ssh/sshd_config; echo '--- sshd가 실제로 적용한 값:'; sudo sshd -T | grep -Ei '^(port|permitrootlogin) '; echo '--- 듣고 있는 포트:'; sudo ss -tlnp | grep sshd"

step "방화벽: 20022, 15034만 허용" \
     "기본 인바운드 차단 + 두 포트만. 20022는 맥 내부 네트워크에서만(명세보다 엄격). SSH 20022를 확인한 뒤에 켰다(먼저 켜면 접속이 끊김)" 2-firewall \
     "echo '--- 넣은 규칙(ufw가 기억하는 명령 그대로):'; sudo ufw show added | tail -n +2; echo '--- 지금 적용된 상태:'; sudo ufw status verbose"

step_mac "밖에서 들어와 보기: 방화벽 → sshd → 인증" \
     "요청은 방화벽에서 먼저 걸러지고(22·8080은 응답 없음), 통과한 20022만 sshd에 닿는다. root는 인증에서 거부, 일반 계정+키는 로그인" \
     "nc -z -G 3 $VM_HOST 22 && echo '22: 열림' || echo '22: 닫힘(응답 없음)'; nc -z -G 3 $VM_HOST 8080 && echo '8080: 열림' || echo '8080: 닫힘(응답 없음)'; nc -z -G 3 $VM_HOST 20022 && echo '20022: 열림' || echo '20022: 닫힘'; ssh -i ~/.ssh/b4-1_agent -o IdentitiesOnly=yes -o BatchMode=yes -o ConnectTimeout=5 -p 20022 root@$VM_HOST true; ssh -i ~/.ssh/b4-1_agent -o IdentitiesOnly=yes -o BatchMode=yes -o ConnectTimeout=5 -p 20022 ubuntu@$VM_HOST whoami"

step "계정·그룹: 역할 기반" \
     "agent-test는 agent-core가 아님. sudo 규칙 파일에 agent-admin의 'ufw status' 한 명령만 적었고, 그대로 적용됨" 3-accounts \
     "id agent-admin; id agent-dev; id agent-test; echo '--- sudo 규칙 파일(/etc/sudoers.d/agent-admin-ufw):'; sudo grep -v '^#' /etc/sudoers.d/agent-admin-ufw; echo '--- 적용된 sudo 권한:'; sudo -l -U agent-admin | tail -1"

step "디렉토리 권한: 공유 vs 보안" \
     "agent-test는 공유 폴더에 쓸 수 있지만, 보안 폴더(api_keys)는 목록부터 거부" 4-dirs \
     "sudo ls -ld /opt/agent-app/upload_files /opt/agent-app/api_keys /var/log/agent-app; echo '--- api_keys의 ACL:'; sudo getfacl -p /opt/agent-app/api_keys 2>/dev/null | grep -Ev '^(#|$)'; echo '--- agent-test로 시도:'; sudo -u agent-test test -w /opt/agent-app/upload_files && echo 'upload_files 쓰기: 가능'; sudo -u agent-test ls /opt/agent-app/api_keys"

step "앱 실행: 환경 변수와 Boot 5단계" \
     "값 파일 → 로그인 때 읽는 스크립트 → 새 로그인 셸이 받은 값. 앱은 root가 아닌 agent-admin으로 실행" 5-app \
     "echo '--- 값 파일(/opt/agent-app/agent-app.env):'; sudo cat /opt/agent-app/agent-app.env; echo '--- 로그인 때 읽는 스크립트(/etc/profile.d/agent-app.sh):'; grep -v '^#' /etc/profile.d/agent-app.sh; echo '--- 새 로그인 셸이 받은 값:'; sudo -iu agent-admin env | grep ^AGENT_ | sort; echo '--- 앱 실행 계정:'; ps -o user:12=,pid=,cmd= -C agent-app-linux; echo '--- Boot 기록(boot.log):'; sudo grep -E '\[[1-5]/5\]|READY' /var/log/agent-app/boot.log"

step "monitor.sh 실행" \
     "프로세스·포트(실패 시 exit 1) → 방화벽(경고만) → 자원(임계값 경고) → 로그 기록" 6-monitor \
     "sudo -u agent-admin /opt/agent-app/bin/monitor.sh; echo \"(exit \$?)\""

step "cron: agent-admin이 매분 실행" \
     "root가 아닌 agent-admin의 crontab, cron 실행 기록과 로그가 분마다 짝을 이룸" 7-cron \
     "echo '--- 등록한 crontab:'; sudo crontab -l -u agent-admin | grep -v '^#'; echo '--- cron 실행 기록:'; sudo journalctl -u cron -n 30 --no-pager | grep CMD | tail -n 3 | cut -c1-80; echo '--- monitor.log:'; sudo tail -n 4 /var/log/agent-app/monitor.log"

# @scene 10 | 1분 뒤 로그 증가 확인 | 다음 분의 cron 실행으로 monitor.log 줄 수가 늘어남 | wc -l < /var/log/agent-app/monitor.log; (다음 분까지 대기); wc -l < /var/log/agent-app/monitor.log; tail -n 2 /var/log/agent-app/monitor.log
n=$((n+1))
if [ "$n" -ge "$FROM" ]; then
scene_sync "$n"
echo "${B}[$n] 1분 뒤 로그 증가 확인${N}"
echo "${Y}  확인 포인트: 다음 분의 cron 실행으로 monitor.log 줄 수가 늘어남${N}"
if [ $AUTO -eq 1 ]; then echo "${D}  (--auto: 대기 생략)${N}"
elif pause; then
    before=$("${SSH[@]}" 'sudo wc -l < /var/log/agent-app/monitor.log')
    echo "  지금 줄 수: $before — 다음 분 cron 실행을 기다립니다..."
    wait_s=$(( 65 - 10#$(date +%S) ))
    sleep "$wait_s"
    after=$("${SSH[@]}" 'sudo wc -l < /var/log/agent-app/monitor.log')
    echo "  ${G}$before → $after줄${N}"
    st=$(mktemp); printf 'before=%s\nafter=%s\n' "$before" "$after" > "$st"
    "${SSH[@]}" 'sudo tail -n 2 /var/log/agent-app/monitor.log' | tee -a "$st"
    live_put "$n" "$st"; rm -f "$st"
fi
next
fi

step_mac "검증: 수용 기준 자동 검사" \
     "섹션 0~7의 수용 기준을 실제 상태로 다시 확인 — 전부 PASS여야 한다" \
     "./check.sh 2>&1 | grep -E '^(== [0-9]|\\[PASS\\]|\\[FAIL\\]|###)'"

scene_sync v1
[ -n "$SYNC_PID" ] && wait "$SYNC_PID" 2>/dev/null
echo "${B}== 시연 끝 — 전체 검사는 ./check.sh, 증거와 설명은 README.md ==${N}"
