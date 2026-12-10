#!/bin/bash
# B4-1 수용 기준 검사 — 맥에서 실행해 SSH로 VM을 검사한다(조회만, monitor.sh 1회 실행 제외)
# 사용: ./check.sh [섹션 ...]   예) ./check.sh        (전체)
#                                   ./check.sh 1-ssh 7-cron
# 결과 원문은 evidence/<섹션>.txt에 저장된다.
cd "$(dirname "$0")" || exit 1
VM_HOST=192.168.252.2
SSH=(ssh -i "$HOME/.ssh/b4-1_agent" -o IdentitiesOnly=yes -o ConnectTimeout=5 -p 20022 "ubuntu@$VM_HOST")
ALL=(0-env 1-ssh 2-firewall 3-accounts 4-dirs 5-app 6-log 7-cron 6-monitor)  # 6-monitor(수동 실행)는 7-cron 판정에 섞이지 않게 마지막
[ $# -gt 0 ] && SECTIONS=("$@") || SECTIONS=("${ALL[@]}")
mkdir -p evidence
total_fail=0

# 맥 쪽에서만 확인할 수 있는 항목(외부에서 본 포트)
# 15034는 접속 시험하지 않는다: 제공 앱이 연결을 accept하지 않고 backlog가 1이라,
# 시험 연결이 대기열을 채우면 이후 접속이 차단된 것처럼 보인다(앱 재시작 전까지). 허용 여부는 2-3(UFW 규칙)으로 판정
mac_ports() {
    echo "== 2-mac. 외부(맥)에서 본 포트 ($(date '+%F %T')) =="
    local fail=0
    if nc -z -G 3 "$VM_HOST" 20022 2>/dev/null; then echo "\$ nc -z $VM_HOST 20022 → 열림"; echo "[PASS] 2-5 20022 외부 접속 가능"
    else echo "\$ nc -z $VM_HOST 20022 → 닫힘/차단"; echo "[FAIL] 2-5 20022 외부 접속 가능"; fail=1; fi
    if nc -z -G 3 "$VM_HOST" 22 2>/dev/null; then echo "\$ nc -z $VM_HOST 22 → 열림"; echo "[FAIL] 2-6 22는 외부에서 닫힘"; fail=1
    else echo "\$ nc -z $VM_HOST 22 → 닫힘/차단"; echo "[PASS] 2-6 22는 외부에서 닫힘"; fi
    echo "(15034는 접속 시험 생략 — 앱이 연결을 받지 않아 시험이 대기열을 채움. 허용 여부는 2-3 UFW 규칙으로 판정)"
    return $fail
}

for s in "${SECTIONS[@]}"; do
    if [ ! -f "check/$s.sh" ]; then echo "알 수 없는 섹션: $s"; total_fail=1; continue; fi
    {
        cat check/lib.sh "check/$s.sh" | "${SSH[@]}" bash -s
        rc=$?
        if [ "$s" = 2-firewall ]; then mac_ports || rc=1; fi
        exit $rc
    } 2>&1 | tee "evidence/$s.txt"
    [ "${PIPESTATUS[0]}" -eq 0 ] || total_fail=1
    echo
done
[ $total_fail -eq 0 ] && echo "### 전체 PASS" || echo "### FAIL 있음 — 위 출력 확인"
exit $total_fail
