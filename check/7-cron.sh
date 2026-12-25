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

echo "\$ sudo journalctl -u cron --since \"$SINCE\" -o short-iso | grep '(agent-admin) CMD (/opt/agent-app/bin/monitor.sh'"
runs=$(sudo journalctl -u cron --since "$SINCE" --no-pager -o short-iso | grep '(agent-admin) CMD (/opt/agent-app/bin/monitor.sh'); echo "$runs" | cut -c1-100
echo "\$ sudo awk '\$0 >= \"[$SINCE\"' $LOG   (기준 시각 이후 로그 줄)"
recent=$(sudo awk -v s="[$SINCE" '$0 >= s' "$LOG"); echo "$recent"
re='^\[[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2}\] PID:[0-9]+ CPU:[0-9.]+% MEM:[0-9.]+% DISK_USED:[0-9]+%$'
normal=$(echo "$recent" | grep -E "$re")
# 판정: cron이 monitor.sh를 실행한 각 시각 직후 10초 안에 정상 줄이 생겼는가.
#       수동 실행(시연·검사 중 monitor.sh 직접 실행)으로 생긴 줄은 시각이 달라 판정에 섞이지 않는다.
#       방금(15초 안) 실행된 것은 아직 기록 중일 수 있어 제외한다.
echo "  판정: cron 실행 시각마다, 그 시각부터 10초 안에 생긴 정상 줄을 센다(1개 이상이면 통과)"
now=$(date +%s); ok=0; k=0; used=0
while read -r iso _; do
    [ -z "$iso" ] && continue
    t=$(date -d "$iso" +%s); [ $((now - t)) -lt 15 ] && continue
    c=0
    while read -r l; do
        [ -z "$l" ] && continue
        ts=$(date -d "${l:1:19}" +%s)
        [ "$ts" -ge "$t" ] && [ "$ts" -le $((t + 10)) ] && c=$((c + 1))
    done <<< "$normal"
    echo "  $(date -d "@$t" +%T) cron 실행 → 10초 안의 정상 줄 ${c}개"
    [ "$c" -ge 1 ] || ok=1; k=$((k + 1)); used=$((used + c))
done <<< "$runs"
total=$(echo "$normal" | grep -c .)
[ $((total - used)) -gt 0 ] && echo "  (그 밖의 정상 줄 $((total - used))개 = 수동 실행, 판정에서 제외)"
[ $k -ge 2 ] || ok=1
result $ok "7-4 cron이 agent-admin으로 매분 실행되고, 실행마다 10초 안에 로그 1줄 증가(지난 ${k}회)"

echo "$recent" | grep -qE 'status unknown|is not active'
[ $? -ne 0 ] && [ $k -ge 1 ]
result $? "7-5 cron 실행분이 정상 형식이고 방화벽 'status unknown' 오판 없음"

echo "\$ sudo ls -l $ERRLOG ; sudo cat $ERRLOG"
sudo ls -l "$ERRLOG"; sudo cat "$ERRLOG"
sudo test -f "$ERRLOG"
result $? "7-6 cron 실패 확인 경로(cron-error.log) 존재 — 크기 $(sudo stat -c %s "$ERRLOG")바이트(0 = 실패 없음)"

footer
