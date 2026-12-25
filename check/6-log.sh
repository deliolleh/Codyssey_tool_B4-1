header "6. monitor.log 누적 기록"
L=/var/log/agent-app/monitor.log
show "sudo ls -l /var/log/agent-app/ | grep monitor"
show "sudo tail -n 12 $L"
re='^\[[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2}\] PID:[0-9]+ CPU:[0-9.]+% MEM:[0-9.]+% DISK_USED:[0-9]+%$'
n=$(sudo tail -n 30 $L | grep -cE "$re"); echo "최근 30줄 중 정상 형식 줄: $n"
[ "$n" -ge 5 ]; result $? "6-6 정상 줄이 명세 형식([시각] PID CPU MEM DISK_USED)으로 누적"
sz=$(sudo stat -c %s $L); cnt=$(sudo ls /var/log/agent-app/ | grep -c '^monitor\.log'); echo "현재 크기 ${sz}B, monitor.log 관련 파일 ${cnt}개"
[ "$sz" -le 10485760 ] && [ "$cnt" -le 10 ]; result $? "6-7 현재 10MB 이하·파일 10개 이하(회전 동작 자체는 12-07 시험 기록)"
echo "\$ sudo -u <계정> test -w $L   # 계정마다 실제로 쓰기를 시도"
can agent-admin -w $L && can agent-dev -w $L && ! can agent-test -w $L; result $? "6-8 agent-admin(cron)·agent-dev(수동)는 로그에 쓰기 가능, agent-test는 불가"
footer
