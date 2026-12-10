# check/*.sh 공통 함수 — VM 안에서 ubuntu 계정으로 실행된다(조회만, 상태 변경 없음)
pass=0; fail=0
# show: 명령을 화면에 보여주고 실행한다(증거 화면에 명령과 출력이 짝지어 남도록)
show() { echo "\$ $*"; eval "$@"; }
result() { if [ "$1" = 0 ]; then echo "[PASS] $2"; pass=$((pass+1)); else echo "[FAIL] $2"; fail=$((fail+1)); fi; }
header() { echo "== $1 ($(date '+%F %T'), $(hostname)) =="; }
footer() { echo "== 결과: PASS $pass / FAIL $fail =="; [ "$fail" -eq 0 ]; }
