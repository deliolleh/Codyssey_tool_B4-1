# 섹션 7(cron) 수용 기준 검사 — VM 안에서 ubuntu 계정으로 실행(sudo 조회만 사용, 상태 변경 없음)
# SINCE: 이 시각 이후의 로그 줄만 cron 실행분으로 본다. 없으면 3분 전
SINCE="${SINCE:-$(date -d '3 minutes ago' '+%F %T')}"
LOG=/var/log/agent-app/monitor.log
ERRLOG=/var/log/agent-app/cron-error.log
header "7. cron"

echo "\$ sudo crontab -l -u agent-admin"
tab=$(sudo crontab -l -u agent-admin 2>&1); echo "$tab"
echo "$tab" | grep -Eq '^\* \* \* \* \* /opt/agent-app/bin/monitor\.sh >/dev/null 2>>/var/log/agent-app/cron-error\.log$'
result $? "7-1 agent-admin crontab에 매분 monitor.sh 항목"

echo "\$ sudo crontab -l -u root ; grep -rl monitor.sh /etc/cron.d /etc/crontab"
sudo crontab -l -u root 2>&1
others=$(sudo grep -rl 'monitor.sh' /etc/cron.d /etc/crontab 2>/dev/null)
echo "${others:-(없음)}"
! sudo crontab -l -u root 2>/dev/null | grep -q monitor.sh && [ -z "$others" ]
result $? "7-2 root crontab·/etc/cron.d·/etc/crontab에는 없음"

echo "\$ systemctl is-active cron"
st=$(systemctl is-active cron); echo "$st"
[ "$st" = active ]
result $? "7-3 cron 데몬 동작 중"

echo "\$ sudo journalctl -u cron --since \"$SINCE\" | grep '(agent-admin) CMD (/opt/agent-app/bin/monitor.sh'"
runs=$(sudo journalctl -u cron --since "$SINCE" --no-pager | grep '(agent-admin) CMD (/opt/agent-app/bin/monitor.sh'); echo "$runs"
echo "\$ sudo awk '\$0 >= \"[$SINCE\"' $LOG   (기준 시각 이후 로그 줄)"
recent=$(sudo awk -v s="[$SINCE" '$0 >= s' "$LOG"); echo "$recent"
re='^\[[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2}\] PID:[0-9]+ CPU:[0-9.]+% MEM:[0-9.]+% DISK_USED:[0-9]+%$'
now_min=$(date '+%H:%M')
# 판정: 현재 분(실행 중일 수 있음)을 뺀, cron이 실행된 각 분마다 정상 줄이 정확히 1개
mins=$(echo "$runs" | awk '{print substr($3,1,5)}' | sort -u | grep -vx "$now_min")
ok=0; k=0
for m in $mins; do
    c=$(echo "$recent" | grep -E "$re" | grep -c "^\[[0-9-]* $m:")
    echo "  $m  cron 실행 → 정상 줄 ${c}개"; [ "$c" -eq 1 ] || ok=1; k=$((k+1))
done
[ $k -ge 2 ] || ok=1
result $ok "7-4 cron이 agent-admin으로 매분 실행되고, 실행한 분마다 로그가 정확히 1줄 증가(지난 ${k}분)"

echo "$recent" | grep -qE 'status unknown|is not active'
[ $? -ne 0 ] && [ $k -ge 1 ]
result $? "7-5 cron 실행분이 정상 형식이고 방화벽 'status unknown' 오판 없음"

echo "\$ sudo ls -l $ERRLOG ; sudo cat $ERRLOG"
sudo ls -l "$ERRLOG"; sudo cat "$ERRLOG"
sudo test -f "$ERRLOG"
result $? "7-6 cron 실패 확인 경로(cron-error.log) 존재 — 크기 $(sudo stat -c %s "$ERRLOG")바이트(0 = 실패 없음)"

footer
