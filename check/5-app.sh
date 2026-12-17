header "5. 앱 실행 환경"
show "sudo -iu agent-admin env | grep ^AGENT_ | sort"
e=$(sudo -iu agent-admin env)
ok=0; for kv in AGENT_HOME=/opt/agent-app AGENT_PORT=15034 AGENT_UPLOAD_DIR=/opt/agent-app/upload_files AGENT_KEY_PATH=/opt/agent-app/api_keys AGENT_LOG_DIR=/var/log/agent-app; do echo "$e" | grep -qx "$kv" || ok=1; done
result $ok "5-1 새 로그인 셸에 AGENT_* 5개가 기대값으로 설정(KEY_PATH는 결정 5-5: 앱 요구에 맞춘 폴더 경로)"
! sudo -iu agent-test env | grep -q '^AGENT_'; result $? "5-2 agent-core가 아닌 계정(agent-test)에는 적용 안 됨(결정 5-1)"
show "sudo cat -A /opt/agent-app/api_keys/t_secret.key"
[ "$(sudo cat -A /opt/agent-app/api_keys/t_secret.key)" = 'agent_api_key_test$' ]; result $? "5-3 키 파일 내용 정확히 1줄"
show "ps -o user=,pid=,ni=,cmd= -C agent-app-linux"
u=$(ps -o user= -C agent-app-linux | sort -u); [ -n "$u" ] && ! echo "$u" | grep -qx root; result $? "5-4 앱이 root가 아닌 계정($u)으로 실행"
show "sudo grep -E '\[[1-5]/5\]|READY' /var/log/agent-app/boot.log   # 앱 시작 시 처음 40줄 기록"
b=$(sudo cat /var/log/agent-app/boot.log 2>/dev/null)
# boot.log는 마지막 시작 때의 기록이라 앱이 없어도 READY가 남는다 → 지금 실행 중인 앱의 시작 이후에 쓰였는지도 본다
pid=$(pgrep -o -x agent-app-linux); mt=$(sudo stat -c %Y /var/log/agent-app/boot.log 2>/dev/null || echo 0); fresh=1
if [ -n "$pid" ]; then st=$(( $(date +%s) - $(ps -o etimes= -p "$pid" | tr -d ' ') )); [ "$mt" -ge $((st - 5)) ] && fresh=0; fi
[ $fresh -eq 0 ] || echo "(boot.log가 지금 실행 중인 앱의 기록이 아님: 기록 $(date -d @"$mt" '+%m-%d %T'), 앱 시작 ${pid:+$(date -d @"$st" '+%m-%d %T')}${pid:-없음})"
[ $fresh -eq 0 ] && [ "$(echo "$b" | grep -cE '\[[1-5]/5\].*\[OK\]')" -eq 5 ] && echo "$b" | grep -q 'Agent READY'; result $? "5-5 Boot 5단계 [OK] + Agent READY"
show "ss -tlnH 'sport = :15034'"
ss -tlnH 'sport = :15034' | grep -q '0.0.0.0:15034'; result $? "5-6 0.0.0.0:15034 LISTEN"
footer
