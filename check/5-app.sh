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
show "sudo -iu agent-admin tmux capture-pane -p -t agent -S - | grep -E '\[[1-5]/5\]|READY'"
b=$(sudo -iu agent-admin tmux capture-pane -p -t agent -S - 2>/dev/null)
[ "$(echo "$b" | grep -cE '\[[1-5]/5\].*\[OK\]')" -eq 5 ] && echo "$b" | grep -q 'Agent READY'; result $? "5-5 Boot 5단계 [OK] + Agent READY"
show "ss -tlnH 'sport = :15034'"
ss -tlnH 'sport = :15034' | grep -q '0.0.0.0:15034'; result $? "5-6 0.0.0.0:15034 LISTEN"
footer
