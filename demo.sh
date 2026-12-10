#!/bin/bash
# B4-1 시연 스크립트 — 맥에서 실행. 단계마다 명령을 먼저 보여주고 Enter를 누르면 VM에서 실행한다.
# 사용: ./demo.sh          (단계마다 Enter 대기)
#       ./demo.sh --auto   (대기 없이 끝까지 — 리허설·점검용)
# 실시간 실행이 실패한 단계는 docs/evidence/<섹션>.txt(저장된 증거)를 대신 보여준다.
# 주의: 맥에서 15034로 접속 시험을 하지 않는다(앱이 연결을 받지 않아 대기열이 차면 앱 재시작 필요).
cd "$(dirname "$0")" || exit 1
VM_HOST=192.168.252.2
KEY="$HOME/.ssh/b4-1_agent"
SSH=(ssh -i "$KEY" -o IdentitiesOnly=yes -o ConnectTimeout=5 -p 20022 "ubuntu@$VM_HOST")
AUTO=0; [ "$1" = --auto ] && AUTO=1
B=$'\e[1m'; D=$'\e[2m'; G=$'\e[32m'; Y=$'\e[33m'; R=$'\e[31m'; N=$'\e[0m'
n=0

pause() { [ $AUTO -eq 1 ] && return; read -r -p "${D}  (Enter: 실행)${N}" _; }
next()  { [ $AUTO -eq 1 ] && { echo; return; }; echo; read -r -p "${D}  (Enter: 다음 단계)${N}" _; clear; }

# step <제목> <확인 포인트> <대체 증거 섹션> <VM 명령>
step() {
    local title=$1 point=$2 evid=$3 cmd=$4
    n=$((n+1))
    echo "${B}[$n] $title${N}"
    echo "${Y}  확인 포인트: $point${N}"
    echo "${D}  \$ $cmd${N}"
    pause
    "${SSH[@]}" "$cmd"
    if [ $? -eq 255 ]; then   # 255 = SSH 연결 실패(원격 명령의 실패는 시연 내용일 수 있으므로 대체하지 않음)
        echo "${R}  VM 연결 실패 → 저장된 증거(docs/evidence/$evid.txt)를 보여줍니다${N}"
        cat "docs/evidence/$evid.txt" 2>/dev/null || echo "${R}  저장된 증거도 없음${N}"
    fi
    next
}

# step_mac <제목> <확인 포인트> <맥 명령> — 외부(맥)에서 보는 단계
step_mac() {
    local title=$1 point=$2 cmd=$3
    n=$((n+1))
    echo "${B}[$n] $title${N}"
    echo "${Y}  확인 포인트: $point${N}"
    echo "${D}  [Mac] \$ $cmd${N}"
    pause
    bash -c "$cmd"
    next
}

clear
echo "${B}== B4-1 시연: 컴퓨터가 알아서 자기 상태를 점검하게 만들기 ==${N}"
echo
echo "${B}[0] 사전 조건 점검${N}"
ok=1
if nc -z -G 3 "$VM_HOST" 20022 2>/dev/null; then echo "${G}  ✔ VM SSH(20022) 접속 가능${N}"
else echo "${R}  ✘ VM에 접속 불가 → 'multipass start agent' 실행(약 3분 뒤 시간 초과 메시지는 무시) 후 다시 시작${N}"; ok=0; fi
if [ $ok -eq 1 ]; then
    if "${SSH[@]}" 'pgrep -x agent-app-linux >/dev/null && ss -tlnH "sport = :15034" | grep -q .'; then
        echo "${G}  ✔ 앱 실행 중, 15034 LISTEN${N}"
    else
        echo "${Y}  ! 앱이 꺼져 있음 → 시작합니다(tmux 세션 'agent', 실행 계정 agent-admin)${N}"
        "${SSH[@]}" 'sudo -iu agent-admin tmux kill-session -t agent 2>/dev/null; sudo -iu agent-admin tmux new-session -d -s agent -x 120 -y 50 /opt/agent-app/app/agent-app-linux-arm64; for i in $(seq 1 10); do ss -tlnH "sport = :15034" | grep -q . && break; sleep 1; done; ss -tlnH "sport = :15034"'
    fi
else
    echo "${Y}  VM 없이 진행하면 각 단계는 저장된 증거로 대체됩니다${N}"
fi
next

step "실습 환경" \
     "Ubuntu 22.04, arm64 — 제공 앱도 arm64 빌드" 0-env \
     "grep PRETTY_NAME /etc/os-release; uname -m"

step "SSH: 포트 20022, root 원격 접속 차단" \
     "파일 내용이 아니라 '실제로 적용된 값'(sshd -T)으로 확인" 1-ssh \
     "sudo sshd -T | grep -Ei '^(port|permitrootlogin) '; sudo ss -tlnp | grep sshd"

step_mac "SSH: 외부에서 본 모습" \
     "22는 닫힘, root는 20022로도 거부" \
     "nc -z -G 3 $VM_HOST 22 && echo '22: 열림' || echo '22: 닫힘'; ssh -i ~/.ssh/b4-1_agent -o IdentitiesOnly=yes -o BatchMode=yes -o ConnectTimeout=5 -p 20022 root@$VM_HOST true"

step "방화벽: 20022, 15034만 허용" \
     "기본 인바운드 차단 + 두 포트만. 20022는 맥 내부 네트워크에서만(명세보다 엄격)" 2-firewall \
     "sudo ufw status verbose"

step "계정·그룹: 역할 기반" \
     "agent-test는 agent-core가 아님. sudo는 agent-admin의 'ufw status' 한 명령뿐" 3-accounts \
     "id agent-admin; id agent-dev; id agent-test; sudo -l -U agent-admin | tail -1"

step "디렉토리 권한: 공유 vs 보안" \
     "agent-test는 공유 폴더에 쓸 수 있지만, 보안 폴더(api_keys)는 목록부터 거부" 4-dirs \
     "sudo ls -ld /opt/agent-app/upload_files /opt/agent-app/api_keys /var/log/agent-app; echo '--- agent-test로 시도:'; sudo -u agent-test test -w /opt/agent-app/upload_files && echo 'upload_files 쓰기: 가능'; sudo -u agent-test ls /opt/agent-app/api_keys"

step "앱 실행: 환경 변수와 Boot 5단계" \
     "새 로그인 셸에 AGENT_* 적용, 앱은 root가 아닌 agent-admin으로 실행" 5-app \
     "sudo -iu agent-admin env | grep ^AGENT_ | sort; ps -o user:12=,pid=,cmd= -C agent-app-linux; sudo -iu agent-admin tmux capture-pane -p -t agent -S - | grep -E '\[[1-5]/5\]|READY'"

step "monitor.sh 실행" \
     "프로세스·포트(실패 시 exit 1) → 방화벽(경고만) → 자원(임계값 경고) → 로그 기록" 6-monitor \
     "sudo -u agent-admin /opt/agent-app/bin/monitor.sh; echo \"(exit \$?)\""

step "cron: agent-admin이 매분 실행" \
     "root가 아닌 agent-admin의 crontab, cron 실행 기록과 로그가 분마다 짝을 이룸" 7-cron \
     "sudo crontab -l -u agent-admin | grep -v '^#'; sudo journalctl -u cron -n 30 --no-pager | grep CMD | tail -n 3 | cut -c1-80; sudo tail -n 4 /var/log/agent-app/monitor.log"

n=$((n+1))
echo "${B}[$n] 1분 뒤 로그 증가 확인${N}"
echo "${Y}  확인 포인트: 다음 분의 cron 실행으로 monitor.log 줄 수가 늘어남${N}"
if [ $AUTO -eq 1 ]; then echo "${D}  (--auto: 대기 생략)${N}"
else
    before=$("${SSH[@]}" 'sudo wc -l < /var/log/agent-app/monitor.log')
    echo "  지금 줄 수: $before — 다음 분 cron 실행을 기다립니다..."
    wait_s=$(( 65 - 10#$(date +%S) ))
    sleep "$wait_s"
    after=$("${SSH[@]}" 'sudo wc -l < /var/log/agent-app/monitor.log')
    echo "  ${G}$before → $after줄${N}"
    "${SSH[@]}" 'sudo tail -n 2 /var/log/agent-app/monitor.log'
fi
echo
echo "${B}== 시연 끝 — 전체 검사는 ./check.sh, 증거와 설명은 docs/수행내역서.md ==${N}"
