# check/*.sh 공통 함수 — VM 안에서 ubuntu 계정으로 실행된다(조회만, 상태 변경 없음)
pass=0; fail=0
# show: 명령을 화면에 보여주고 실행한다(증거 화면에 명령과 출력이 짝지어 남도록)
show() { echo "\$ $*"; eval "$@"; }
# can: 그 계정으로 실제로 접근해 본다(sudo -u 계정 test -r|-w|-x 경로). 시도와 결과를 한 줄씩 화면에 남긴다
can() { local lab; case $2 in -r) lab=읽기 ;; -w) lab=쓰기 ;; -x) lab=통과 ;; esac
        if sudo -u "$1" test "$2" "$3"; then echo "  $1 $lab($2) $3 → 가능"; return 0; else echo "  $1 $lab($2) $3 → 불가"; return 1; fi; }
result() { if [ "$1" = 0 ]; then echo "[PASS] $2"; pass=$((pass+1)); else echo "[FAIL] $2"; fail=$((fail+1)); fi; }
header() { echo "== $1 ($(date '+%F %T'), $(hostname)) =="; }
footer() { echo "== 결과: PASS $pass / FAIL $fail =="; [ "$fail" -eq 0 ]; }
