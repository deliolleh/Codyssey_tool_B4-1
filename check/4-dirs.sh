header "4. 디렉토리·권한"
D="/opt/agent-app /opt/agent-app/upload_files /opt/agent-app/api_keys /var/log/agent-app"
show "sudo ls -ld $D"
show "sudo getfacl -p /opt/agent-app/upload_files /opt/agent-app/api_keys /var/log/agent-app 2>/dev/null | grep -Ev '^$'"
ok=0; for d in /opt/agent-app/upload_files /opt/agent-app/api_keys /var/log/agent-app; do [ "$(sudo stat -c %A $d | cut -c8-10)" = "---" ] || ok=1; done; result $ok "4-1 세 디렉토리 모두 '기타' 권한 없음 (---)"
echo "\$ sudo -u <계정> test -r|-w|-x <경로>   # 계정마다 실제로 읽기·쓰기·통과를 시도"
can agent-test -w /opt/agent-app/upload_files && can agent-dev -w /opt/agent-app/upload_files; result $? "4-2 upload_files: agent-common(test·dev) 쓰기 가능"
can agent-admin -w /opt/agent-app/api_keys && can agent-dev -w /opt/agent-app/api_keys && ! can agent-test -x /opt/agent-app/api_keys && ! can agent-test -r /opt/agent-app/api_keys; result $? "4-3 api_keys: core만 접근, agent-test는 진입·목록 거부"
can agent-admin -w /var/log/agent-app && can agent-dev -w /var/log/agent-app && ! can agent-test -r /var/log/agent-app && ! can agent-test -w /var/log/agent-app; result $? "4-4 /var/log/agent-app: core만 읽기·쓰기"
can agent-test -x /opt/agent-app && can agent-dev -x /opt/agent-app; result $? "4-5 각 계정이 \$AGENT_HOME 경로를 통과(x)"
ok=0; for d in /opt/agent-app/upload_files /opt/agent-app/api_keys /var/log/agent-app; do
    g=$(sudo stat -c %G $d); a=$(sudo getfacl -p $d 2>/dev/null)
    for want in "default:group::rwx" "default:group:$g:rwx" "default:mask::rwx" "default:other::---"; do echo "$a" | grep -qx "$want" || ok=1; done
    sudo test -g $d || ok=1
done; result $ok "4-6 새 파일도 정책을 따름(setgid + 기본 ACL)"
footer
