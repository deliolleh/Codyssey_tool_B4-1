header "0. 실습 환경"
show "grep -E '^(PRETTY_NAME|VERSION_ID)=' /etc/os-release; uname -m"
grep -q 'VERSION_ID="22.04"' /etc/os-release; result $? "0-1 Ubuntu 22.04"
[ "$(uname -m)" = aarch64 ]; result $? "0-2 aarch64(arm64) — 제공 앱 arm64 빌드 사용"
show "sudo ls -l /opt/agent-app/app/"
sudo test -f /opt/agent-app/app/agent-app-linux-arm64; result $? "0-3 제공 앱(arm64)이 환경 안에 있음"
show "systemctl is-active ssh cron; command -v ufw"
systemctl is-active -q ssh && systemctl is-active -q cron && command -v ufw >/dev/null; result $? "0-4 sshd·cron 동작, ufw 설치"
footer
