#!/bin/bash
# 섹션 7(cron) 수용 기준 검사 — VM 안에서 ubuntu 계정으로 실행(sudo 조회만 사용, 상태 변경 없음)
# 인자: $1 = 이 시각 이후의 로그 줄만 cron 실행분으로 본다 (예: "2026-12-10 14:10:33")
SINCE="$1"
LOG=/var/log/agent-app/monitor.log
ERRLOG=/var/log/agent-app/cron-error.log
pass=0; fail=0
result() { if [ "$1" = 0 ]; then echo "[PASS] $2"; pass=$((pass+1)); else echo "[FAIL] $2"; fail=$((fail+1)); fi; }

echo "== 7. cron 검사 ($(date '+%F %T')) =="

echo "\$ sudo crontab -l -u agent-admin"
tab=$(sudo crontab -l -u agent-admin 2>&1); echo "$tab"
echo "$tab" | grep -Eq '^\* \* \* \* \* /opt/agent-app/bin/monitor\.sh'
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

echo "\$ sudo awk '\$0 >= \"[$SINCE\"' $LOG   (기준 시각 이후 줄)"
recent=$(sudo awk -v s="[$SINCE" '$0 >= s' "$LOG"); echo "$recent"
normal=$(echo "$recent" | grep -E '^\[[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2}\] PID:[0-9]+ CPU:[0-9.]+% MEM:[0-9.]+% DISK_USED:[0-9]+%$')
n=$(echo "$normal" | grep -c .)
mins=$(echo "$normal" | cut -c2-17 | sort -u | wc -l)
echo "정상 형식 줄: $n / 서로 다른 분: $mins"
[ "$n" -ge 2 ] && [ "$mins" -eq "$n" ]
result $? "7-4 기준 시각 이후 매분 한 줄씩 증가(2줄 이상, 분마다 1줄)"

echo "$recent" | grep -q 'status unknown'
[ $? -ne 0 ] && [ "$n" -ge 1 ]
result $? "7-5 cron 실행분이 정상 형식이고 방화벽 'status unknown' 오판 없음"

echo "\$ sudo ls -l $ERRLOG ; sudo cat $ERRLOG"
sudo ls -l "$ERRLOG"; sudo cat "$ERRLOG"
sudo test -f "$ERRLOG"
result $? "7-6 cron 실패 확인 경로(cron-error.log) 존재 — 크기 $(sudo stat -c %s "$ERRLOG")바이트(0 = 실패 없음)"

echo "== 결과: PASS $pass / FAIL $fail =="
[ "$fail" -eq 0 ]
