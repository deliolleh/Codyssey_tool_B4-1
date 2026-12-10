header "2. 방화벽 (UFW)"
show "sudo ufw status verbose"
s=$(sudo ufw status verbose)
echo "$s" | grep -q '^Status: active'; result $? "2-1 방화벽 활성"
echo "$s" | grep -q 'Default: deny (incoming)'; result $? "2-2 기본 인바운드 차단"
ports=$(echo "$s" | awk '/(ALLOW|LIMIT) IN/ {print $1}' | sort -u | tr '\n' ' ')
echo "허용 규칙 포트: $ports"
[ "$ports" = "15034/tcp 20022/tcp " ]; result $? "2-3 인바운드 허용은 20022/tcp, 15034/tcp뿐(v6 쌍 포함)"
show "grep '^ENABLED' /etc/ufw/ufw.conf; systemctl is-enabled ufw"
grep -qx 'ENABLED=yes' /etc/ufw/ufw.conf && [ "$(systemctl is-enabled ufw)" = enabled ]; result $? "2-4 재부팅 후에도 활성(ENABLED=yes + ufw 서비스 enabled)"
footer
