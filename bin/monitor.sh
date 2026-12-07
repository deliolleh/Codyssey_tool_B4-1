#!/bin/bash
#
# monitor.sh — agent-app 상태 점검·자원 수집·로그 기록
#
#   배치: $AGENT_HOME/bin/monitor.sh (agent-dev:agent-core, 750)
#   실행: agent-admin 의 crontab 이 매분 실행 (agent-core 구성원이면 수동 실행도 가능)
#
#   1) Health Check   : 앱 프로세스·TCP 포트 LISTEN 확인 — 실패하면 [ERROR] 후 exit 1
#   2) Status Check   : 방화벽(UFW) 활성 여부 — 비활성이면 [WARNING] 만 출력하고 계속
#   3) Resource       : CPU / MEM / DISK(/) 사용률 수집, 임계값 초과 시 [WARNING]
#   4) Log            : monitor.log 에 정상 줄 1줄 추가 (+ [ERROR]/[WARNING] 줄도 같은 파일에 기록)
#   5) Log rotation   : monitor.log 가 10MB 이상이면 회전, 현재 파일 포함 최대 10개 유지
#

set -uo pipefail

# ---- 설정 --------------------------------------------------------------------
ENV_FILE=/opt/agent-app/agent-app.env   # AGENT_* 값은 이 파일 한 곳에서 관리한다
APP_NAME=agent-app-linux                # 프로세스 이름 (커널이 15자로 잘라서 보관)

CPU_LIMIT=20      # %
MEM_LIMIT=10      # %
DISK_LIMIT=80     # %

LOG_MAX_BYTES=$((10 * 1024 * 1024))     # 10MB 이상이면 회전
LOG_KEEP=10                             # 현재 파일 포함 최대 개수 (monitor.log + .1 ~ .9)

UFW=/usr/sbin/ufw                       # sudoers 에 이 경로 + "status" 만 허용되어 있다

# ---- 공통 함수 ---------------------------------------------------------------
now() { date '+%Y-%m-%d %H:%M:%S'; }

# 콘솔에 출력하고, 같은 내용을 시각과 함께 monitor.log 에도 남긴다
event() {
    local level=$1; shift
    echo "[$level] $*"
    echo "[$(now)] [$level] $*" >> "$LOG_FILE"
}

# 소수 비교: a > b 이면 참
greater_than() {
    awk -v a="$1" -v b="$2" 'BEGIN { exit !(a > b) }'
}

# ---- 환경 변수 불러오기 (cron 은 로그인 설정 파일을 읽지 않으므로 직접 읽는다) -----
if [ ! -r "$ENV_FILE" ]; then
    echo "[ERROR] cannot read $ENV_FILE (run as an agent-core member)" >&2
    exit 1
fi
set -a
. "$ENV_FILE"
set +a

if [ -z "${AGENT_PORT:-}" ] || [ -z "${AGENT_LOG_DIR:-}" ]; then
    echo "[ERROR] AGENT_PORT / AGENT_LOG_DIR is not set in $ENV_FILE" >&2
    exit 1
fi

LOG_FILE="$AGENT_LOG_DIR/monitor.log"

if ! touch "$LOG_FILE" 2>/dev/null; then
    echo "[ERROR] cannot write $LOG_FILE" >&2
    exit 1
fi

# ---- 로그 회전 ---------------------------------------------------------------
rotate_log() {
    local size i
    size=$(stat -c %s "$LOG_FILE" 2>/dev/null || echo 0)
    [ "$size" -ge "$LOG_MAX_BYTES" ] || return 0

    # 가장 오래된 파일을 지우고, 나머지를 한 칸씩 뒤로 민다
    rm -f "$LOG_FILE.$((LOG_KEEP - 1))"
    for ((i = LOG_KEEP - 2; i >= 1; i--)); do
        [ -f "$LOG_FILE.$i" ] && mv -f "$LOG_FILE.$i" "$LOG_FILE.$((i + 1))"
    done
    mv -f "$LOG_FILE" "$LOG_FILE.1"
    : > "$LOG_FILE"

    event INFO "monitor.log rotated (size ${size} bytes >= ${LOG_MAX_BYTES}, keep ${LOG_KEEP} files)"
}

echo "====== SYSTEM MONITOR RESULT ======"
rotate_log
echo

# ---- 1) Health Check ---------------------------------------------------------
echo "[HEALTH CHECK]"

app_pids=$(pgrep -x "$APP_NAME" | tr '\n' ' ')
if [ -z "$app_pids" ]; then
    echo "Checking process '$APP_NAME'... [FAIL]"
    event ERROR "process '$APP_NAME' is not running"
    exit 1
fi

listen=$(ss -tlnH "sport = :$AGENT_PORT")
if [[ "$listen" != *LISTEN* ]]; then
    echo "Checking process '$APP_NAME'... [OK] (PID: ${app_pids% })"
    echo "Checking port $AGENT_PORT... [FAIL]"
    event ERROR "port $AGENT_PORT is not in LISTEN state"
    exit 1
fi

# 로그에 남길 PID: 포트를 실제로 연 프로세스.
# ss -p 는 같은 계정(또는 root)의 프로세스만 보여주므로, 안 보이면 자식 프로세스로 대신한다.
app_pid=$(ss -tlnpH "sport = :$AGENT_PORT" | grep -o 'pid=[0-9]*' | head -1 | cut -d= -f2)
if [ -z "$app_pid" ]; then
    for p in $app_pids; do
        ppid=$(ps -o ppid= -p "$p" | tr -d ' ')
        case " $app_pids " in *" $ppid "*) app_pid=$p ;; esac
    done
    app_pid=${app_pid:-${app_pids%% *}}
fi

echo "Checking process '$APP_NAME'... [OK] (PID: $app_pid)"
echo "Checking port $AGENT_PORT... [OK]"
echo

# ---- 2) Status Check ---------------------------------------------------------
echo "[STATUS CHECK]"

if fw_out=$(sudo -n "$UFW" status 2>/dev/null); then
    fw_status=${fw_out%%$'\n'*}         # 첫 줄: "Status: active" 또는 "Status: inactive"
    if [ "$fw_status" = "Status: active" ]; then
        echo "Checking firewall (UFW)... [OK] (active)"
    else
        event WARNING "firewall (UFW) is not active (${fw_status:-unknown})"
    fi
else
    event WARNING "firewall (UFW) status unknown — no permission to run 'sudo $UFW status'"
fi
echo

# ---- 3) Resource Monitoring --------------------------------------------------
# CPU: /proc/stat 의 누적 시간을 1초 간격으로 두 번 읽어, 그 사이 '쉬지 않은 시간'의 비율을 구한다
read_cpu() { awk '/^cpu /{ idle=$5+$6; total=0; for(i=2;i<=9;i++) total+=$i; print total, idle }' /proc/stat; }
read -r total1 idle1 < <(read_cpu)
sleep 1
read -r total2 idle2 < <(read_cpu)
cpu=$(awk -v t="$((total2 - total1))" -v i="$((idle2 - idle1))" 'BEGIN { printf "%.1f", (t > 0) ? (t - i) * 100 / t : 0 }')

# MEM: (전체 - 사용 가능) / 전체 — 캐시처럼 언제든 비울 수 있는 메모리는 '사용 중'으로 치지 않는다
mem=$(awk '/^MemTotal:/{ t=$2 } /^MemAvailable:/{ a=$2 } END { printf "%.1f", (t - a) * 100 / t }' /proc/meminfo)

# DISK: 루트 파티션(/)의 Used %
disk=$(df -P / | awk 'NR==2 { gsub("%", "", $5); print $5 }')

echo "[RESOURCE MONITORING]"
echo "CPU Usage : ${cpu}%"
echo "MEM Usage : ${mem}%"
echo "DISK Used : ${disk}%"
echo

greater_than "$cpu"  "$CPU_LIMIT"  && event WARNING "CPU threshold exceeded (${cpu}% > ${CPU_LIMIT}%)"
greater_than "$mem"  "$MEM_LIMIT"  && event WARNING "MEM threshold exceeded (${mem}% > ${MEM_LIMIT}%)"
greater_than "$disk" "$DISK_LIMIT" && event WARNING "DISK threshold exceeded (${disk}% > ${DISK_LIMIT}%)"

# ---- 4) Log ------------------------------------------------------------------
echo "[$(now)] PID:$app_pid CPU:${cpu}% MEM:${mem}% DISK_USED:${disk}%" >> "$LOG_FILE"
echo
echo "[INFO] Log appended: $LOG_FILE"
exit 0
