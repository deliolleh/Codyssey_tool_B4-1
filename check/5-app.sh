header "5. 앱 실행 환경"
show "sudo -iu agent-admin env | grep ^AGENT_ | sort"
e=$(sudo -iu agent-admin env)
ok=0; for kv in AGENT_HOME=/opt/agent-app AGENT_PORT=15034 AGENT_UPLOAD_DIR=/opt/agent-app/upload_files AGENT_KEY_PATH=/opt/agent-app/api_keys AGENT_LOG_DIR=/var/log/agent-app; do echo "$e" | grep -qx "$kv" || ok=1; done
result $ok "5-1 새 로그인 셸에 AGENT_* 5개가 기대값으로 설정(KEY_PATH는 앱이 Boot에서 요구한 폴더 경로, README 5절)"
show "sudo -iu agent-test env | grep -c '^AGENT_'"
! sudo -iu agent-test env | grep -q '^AGENT_'; result $? "5-2 agent-core가 아닌 계정(agent-test)에는 적용 안 됨(env 파일을 읽을 수 있는 계정에만 적용)"
show "sudo cat -A /opt/agent-app/api_keys/t_secret.key"
[ "$(sudo cat -A /opt/agent-app/api_keys/t_secret.key)" = 'agent_api_key_test$' ]; result $? "5-3 키 파일 내용 정확히 1줄"
show "ps -o user=,pid=,ni=,cmd= -C agent-app-linux"
u=$(ps -o user= -C agent-app-linux | sort -u); [ -n "$u" ] && ! echo "$u" | grep -qx root; result $? "5-4 앱이 root가 아닌 계정($u)으로 실행"
show "sudo grep -E '\[[1-5]/5\]|READY' /var/log/agent-app/boot.log   # 앱 시작 시 처음 40줄 기록"
b=$(sudo cat /var/log/agent-app/boot.log 2>/dev/null)
# boot.log는 마지막 시작 때의 기록이라 앱이 없어도 READY가 남는다 → 지금 돌고 있는 앱의 tmux 세션이 만들어진 뒤에 쓰였는지도 본다.
# 기준을 프로세스 실행 시간(ps etimes)으로 잡지 않는 이유: VM이 잠시 멈추면 실행 시간은 멈추고 시계만 앞으로 맞춰져 시작 시각이 늦게 계산된다.
# tmux 세션 생성 시각과 boot.log 수정 시각은 둘 다 그 순간의 시계로 기록되어 어긋나지 않는다.
pid=$(pgrep -o -x agent-app-linux); mt=$(sudo stat -c %Y /var/log/agent-app/boot.log 2>/dev/null || echo 0); fresh=1
pane=$(sudo -iu agent-admin tmux display -p -t agent '#{pane_pid}' 2>/dev/null); made=$(sudo -iu agent-admin tmux display -p -t agent '#{session_created}' 2>/dev/null)
[ -n "$pid" ] && [ -n "$pane" ] && [ "$(ps -o ppid= -p "$pid" | tr -d ' ')" = "$pane" ] && [ "$mt" -ge "${made:-9999999999}" ] && fresh=0
if [ $fresh -eq 0 ]; then
    echo "(boot.log 기록 $(date -d @"$mt" '+%m-%d %T') ≥ 지금 앱의 tmux 세션 생성 $(date -d @"$made" '+%m-%d %T') → 이번 실행의 Boot 기록)"
else
    [ -n "$pid" ] && a="실행 중" || a="없음"; [ -n "$made" ] && t="$(date -d @"$made" '+%m-%d %T') 생성" || t="없음"
    echo "(boot.log가 지금 실행 중인 앱의 기록이 아님: 기록 $(date -d @"$mt" '+%m-%d %T'), 앱 $a, tmux 세션 $t)"
fi
[ $fresh -eq 0 ] && [ "$(echo "$b" | grep -cE '\[[1-5]/5\].*\[OK\]')" -eq 5 ] && echo "$b" | grep -q 'Agent READY'; result $? "5-5 Boot 5단계 [OK] + Agent READY"
show "ss -tlnH 'sport = :15034'"
ss -tlnH 'sport = :15034' | grep -q '0.0.0.0:15034'; result $? "5-6 0.0.0.0:15034 LISTEN"
footer
