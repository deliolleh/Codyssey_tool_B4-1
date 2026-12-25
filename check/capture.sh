#!/bin/bash
# 증거 스크린샷 — 맥 Terminal 창에서 ./check.sh <섹션>을 실행하고 그 창만 캡처한다.
# 사용: check/capture.sh [섹션 ...]   (기본: 전체)
# 결과: evidence/<섹션>.png (+ check.sh가 같은 실행에서 남긴 evidence/<섹션>.txt)
# 필요: 이 스크립트를 실행하는 앱에 '화면 및 시스템 오디오 녹음' 권한
cd "$(dirname "$0")/.." || exit 1
TASK=$(pwd)
ALL=(0-env 1-ssh 2-firewall 3-accounts 4-dirs 5-app 6-log 7-cron 6-monitor)  # 6-monitor(수동 실행)는 7-cron 판정에 섞이지 않게 마지막
[ $# -gt 0 ] && SECTIONS=("$@") || SECTIONS=("${ALL[@]}")
TMP=$(mktemp -d)
ROWS=72   # 캡처 창 높이(줄). 출력이 이보다 길면 앞부분이 밀려나므로 캡처 실패로 처리
failed=()

term() { osascript -e "tell application \"Terminal\"" -e "$1" -e "end tell" 2>/dev/null; }

for s in "${SECTIONS[@]}"; do
    title="B4-1 evidence $s"
    # 창 준비(크기·제목) → go 신호 → 화면·스크롤 기록 지우고 검사 실행 → done 신호 → close 신호까지 대기
    cat > "$TMP/$s.command" <<CMD
#!/bin/zsh
printf '\\e]0;%s\\a' "$title"
touch "$TMP/$s.ready"
while [ ! -f "$TMP/$s.go" ]; do sleep 0.2; done
printf '\\e[3J\\e[H\\e[2J'
cd "$TASK" && ./check.sh $s
touch "$TMP/$s.done"
while [ ! -f "$TMP/$s.close" ]; do sleep 0.5; done
CMD
    chmod +x "$TMP/$s.command"
    open -a Terminal "$TMP/$s.command"
    for i in $(seq 1 60); do [ -f "$TMP/$s.ready" ] && break; sleep 0.5; done
    wid=$(term "set w to first window whose name contains \"$title\"
set t to selected tab of w
set number of columns of t to 120
set number of rows of t to $ROWS
return id of w")
    sleep 0.5; touch "$TMP/$s.go"
    for i in $(seq 1 120); do [ -f "$TMP/$s.done" ] && break; sleep 0.5; done
    sleep 1
    # Terminal 창 자체를 캡처한 뒤(-l: 다른 창이 위에 있어도 이 창만 찍힘) 출력 영역만 잘라낸다
    # (화면 좌표 캡처는 위를 덮은 다른 앱 창이 찍힌 적이 있어 쓰지 않는다. 제목 표시줄의 사용자명·경로도 잘라냄)
    b=$(term "get bounds of window id $wid")            # 왼쪽, 위, 오른쪽, 아래 (포인트)
    IFS=', ' read -r L T R B <<< "$b"
    TB=28; PAD=4                                         # 제목 표시줄 높이, 위 여백
    lh=$(awk -v h=$((B-T-TB-PAD*2)) -v r=$ROWS 'BEGIN{printf "%.3f", h/r}')
    n=$(( $(wc -l < "evidence/$s.txt") + 3 ))
    ch=$(awk -v n=$n -v lh=$lh -v p=$PAD 'BEGIN{printf "%d", n*lh + p*2 + 2}')
    [ $ch -gt $((B-T-TB-4)) ] && ch=$((B-T-TB-4))   # 창 전체 높이와 같아지면 제목 표시줄이 남을 수 있어 여유를 둠
    full="$TMP/$s-window.png"
    if [ "$n" -gt "$ROWS" ]; then echo "캡처 실패: $s — 출력 $((n-3))줄이 창($ROWS줄)보다 길어 앞부분이 잘림"; failed+=("$s"); touch "$TMP/$s.close"; sleep 1; term "close window id $wid" >/dev/null; continue; fi
    if [ -n "$wid" ] && screencapture -x -o -l"$wid" "$full" 2>/dev/null && [ -s "$full" ]; then
        W=$(sips -g pixelWidth "$full" | awk '/pixelWidth/{print $2}')
        k=$(awk -v w=$W -v p=$((R-L)) 'BEGIN{printf "%.4f", w/p}')       # 화면 배율(레티나 2)
        top=$(awk -v t=$TB -v k=$k 'BEGIN{printf "%d", t*k}'); h=$(awk -v c=$ch -v k=$k 'BEGIN{printf "%d", c*k}')
        sips --cropOffset "$top" 0 -c "$h" "$W" "$full" --out "evidence/$s.png" >/dev/null && echo "캡처: evidence/$s.png"
    else echo "캡처 실패: $s"; failed+=("$s"); fi
    touch "$TMP/$s.close"; sleep 1
    [ -n "$wid" ] && term "close window id $wid" >/dev/null
done
rm -rf "$TMP"
[ ${#failed[@]} -eq 0 ] && echo "### 캡처 전부 성공" || echo "### 캡처 실패: ${failed[*]} — 학습자 직접 캡처 대상"
