
#!/bin/bash

set -euo pipefail

# ==========================================
# WEBSITE MONITORING AND AUTO-RECOVERY
# ==========================================

URL_FILE="$HOME/website-monitor/websites.txt"
LOG_DIR="$HOME/website-monitor/logs"
LOG_FILE="$LOG_DIR/website-status.log"
LOCK_FILE="$HOME/website-monitor/monitor.lock"

# Nginx health-check URL (change to your actual website)
NGINX_URL="http://localhost:9000"

# Disk usage warning threshold
DISK_THRESHOLD=80

# Create log directory
mkdir -p "$LOG_DIR"

# Prevent overlapping monitoring runs
exec 9>"$LOCK_FILE"

if ! flock -n 9; then
    echo "Previous monitoring check is still running."
    exit 0
fi

# ==========================================
# CHECK NGINX
# ==========================================

check_nginx() {

    echo "Checking website: $NGINX_URL"

    if curl -fsS --connect-timeout 5 --max-time 15 \
        "$NGINX_URL" >/dev/null 2>&1; then

        echo "[UP] Website is accessible."

    else
        echo "[WARNING] Website is not accessible!"
        echo "Attempting to restart Nginx..."

        if sudo systemctl restart nginx; then

            sleep 5

            if curl -fsS --connect-timeout 5 --max-time 15 \
                "$NGINX_URL" >/dev/null 2>&1; then

                echo "[RECOVERED] Website is running after restart."

            else
                echo "[CRITICAL] Website is still DOWN after restart."
            fi

        else
            echo "[ERROR] Failed to restart Nginx."
        fi
    fi
}

# ==========================================
# CHECK DISK SPACE
# ==========================================

check_disk() {

    echo ""
    echo "Checking disk usage..."

    DISK_USAGE=$(df -P / | awk 'NR==2 {gsub("%","",$5); print $5}')

    echo "Current disk usage: ${DISK_USAGE}%"

    if (( DISK_USAGE > DISK_THRESHOLD )); then

        echo "[WARNING] Disk usage is above ${DISK_THRESHOLD}%!"
        echo "Please clean unnecessary files."

    else

        echo "[OK] Disk usage is normal."

    fi
}

# ==========================================
# CHECK WEBSITE AVAILABILITY
# ==========================================

check_website() {

    local url="$1"
    local index="$2"

    local result
    local curl_status
    local http_code
    local response_time
    local status

    result=$(curl -sS -L \
        --connect-timeout 5 \
        --max-time 15 \
        -o /dev/null \
        -w '%{http_code} %{time_total}' \
        "$url" 2>/dev/null) || true

    http_code=$(echo "$result" | awk '{print $1}')
    response_time=$(echo "$result" | awk '{print $2}')

    if [[ "$http_code" =~ ^[23][0-9][0-9]$ ]]; then

        status="UP"

        output="[UP] $url | HTTP $http_code | ${response_time}s"

    else

        status="DOWN"

        [[ -n "$http_code" ]] || http_code="000"
        [[ -n "$response_time" ]] || response_time="0"

        output="[DOWN] $url | HTTP $http_code | ${response_time}s"

    fi

    # Save result
    printf '%s\n' "$output" > "$TEMP_DIR/$index"

    # Save monitoring history
    printf '%s,%s,%s,%s,%s\n' \
        "$(date '+%Y-%m-%d %H:%M:%S')" \
        "$url" \
        "$status" \
        "$http_code" \
        "$response_time" >> "$LOG_FILE"
}

# ==========================================
# MAIN FUNCTION
# ==========================================

main() {

    echo "=========================================="
    echo "       WEBSITE MONITORING REPORT"
    echo "=========================================="
    echo "Date: $(date)"
    echo ""

    # Step 1: Check Nginx and recover if needed
    check_nginx

    # Step 2: Check disk usage
    check_disk

    # Step 3: Check all websites
    if [[ ! -f "$URL_FILE" ]]; then
        echo "[ERROR] Website list not found: $URL_FILE"
        exit 1
    fi

    TEMP_DIR=$(mktemp -d)
    trap 'rm -rf "$TEMP_DIR"' EXIT

    index=0

    echo ""
    echo "Checking all websites..."

    while IFS= read -r url || [[ -n "$url" ]]; do

        [[ -z "$url" || "$url" == \#* ]] && continue

        index=$((index + 1))

        check_website "$url" "$index" &

    done < "$URL_FILE"

    # Wait for all website checks
    wait

    # Display results
    echo ""
    echo "========== WEBSITE STATUS =========="

    for ((i=1; i<=index; i++)); do
        cat "$TEMP_DIR/$i"
    done

    echo ""
    echo "Monitoring completed."
    echo "Total websites checked: $index"
    echo "Logs saved at: $LOG_FILE"
    echo "=========================================="
}

main "$@"

