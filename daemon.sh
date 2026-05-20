#!/bin/bash

BASE_DIR="/tmp/devops"
FIFO="$BASE_DIR/ipc.fifo"
OUT_FIFO="$BASE_DIR/ipc_out.fifo"
PID_DIR="$BASE_DIR/pids"

mkdir -p "$PID_DIR"

if [[ "$1" == "daemon" ]]; then
    exec 200>"$BASE_DIR/daemon.lock"
    if ! flock -n 200; then exit 1; fi
    
    rm -f "$FIFO" "$OUT_FIFO"
    mkfifo "$FIFO" "$OUT_FIFO"
    
    trap 'rm -rf "$BASE_DIR"; kill $(jobs -p) 2>/dev/null; exit' INT TERM EXIT
    
    while true; do
        if read -r cmd svc args <"$FIFO"; then
            case "$cmd" in
                start)
                    (
                        trap 'kill $cpid 2>/dev/null; exit' INT TERM EXIT
                        while true; do
                            $args &
                            cpid=$!
                            echo "$cpid" > "$PID_DIR/$svc.pid"
                            wait "$cpid"
                            sleep 1
                        done
                    ) &
                    echo $! > "$PID_DIR/${svc}_worker.pid"
                    ;;
                stop)
                    if [[ -f "$PID_DIR/${svc}_worker.pid" ]]; then
                        kill -TERM "$(cat "$PID_DIR/${svc}_worker.pid")" 2>/dev/null
                        kill -TERM "$(cat "$PID_DIR/$svc.pid")" 2>/dev/null
                        rm -f "$PID_DIR/${svc}_worker.pid" "$PID_DIR/$svc.pid"
                    fi
                    ;;
                status)
                    for f in "$PID_DIR"/*_worker.pid; do
                        [[ -e "$f" ]] || continue
                        s=$(basename "$f" _worker.pid)
                        p=$(cat "$PID_DIR/$s.pid" 2>/dev/null)
                        if [[ -n "$p" ]] && [[ -d "/proc/$p" ]]; then
                            mem=$(awk '/VmRSS/ {print $2}' "/proc/$p/status" 2>/dev/null)
                            echo "$s | PID: $p | RAM: ${mem}KB | RUNNING" > "$OUT_FIFO"
                        else
                            echo "$s | STATUS: CRASHED/RESTARTING" > "$OUT_FIFO"
                        fi
                    done
                    echo "EOF" > "$OUT_FIFO"
                    ;;
            esac
        fi
    done
fi

if [[ "$1" == "start" ]]; then
    shift
    svc="$1"
    shift
    echo "start $svc $@" > "$FIFO"
elif [[ "$1" == "stop" ]]; then
    echo "stop $1 x" > "$FIFO"
elif [[ "$1" == "status" ]]; then
    echo "status x x" > "$FIFO"
    while read -r line <"$OUT_FIFO"; do
        [[ "$line" == "EOF" ]] && break
        echo "$line"
    done
fi
