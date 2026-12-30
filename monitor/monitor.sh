
#!/bin/bash

# Website Monitoring Script
# Checks websites every 60 seconds using Cron

URL_FILE="$HOME/website-monitor/websites.txt"
LOG_DIR="$HOME/website-monitor/logs"
LOG_FILE="$LOG_DIR/website-status.log"
LOCK_FILE="$HOME/website-monitor/monitor.lock"

mkdir -p "$LOG_DIR"

# Prevent overlapping monitoring runs
exec 9>"$LOCK_FILE"

if ! flock -n 9; then
    echo "Previous monitoring check is still running."
    exit 0
fi

echo "============================================"
echo "          WEBSITE MONITORING REPORT"
echo "============================================"
echo "Date: $(date)"
echo ""

# Temporary directory for concurrent results
TEMP_DIR=$(mktemp -d)
trap 'rm -rf "$TEMP_DIR"' EXIT

check_website() {

    url="$1"
    index="$2"

    result=$(curl -sS -L \
        --connect-timeout 5 \
        --max-time 15 \
        -o /dev/null \
        -w '%{http_code} %{time_total}' \
        "$url" 2>/dev/null)

    curl_status=$?

    http_code=$(echo "$result" | awk '{print $1}')
    response_time=$(echo "$result" | awk '{print $2}')

    if [ "$curl_status" -eq 0 ] && \
       [[ "$http_code" =~ ^[23][0-9][0-9]$ ]]; then

        status="UP"

        output="[UP] $url | HTTP $http_code | ${response_time}s"

    else

        status="DOWN"

        http_code="${http_code:-000}"
        response_time="${response_time:-0}"

        output="[DOWN] $url | HTTP $http_code | ${response_time}s"

    fi

    # Save display output
    printf '%s\n' "$output" > "$TEMP_DIR/$index"

    # Save monitoring history
    printf '%s,%s,%s,%s,%s\n' \
        "$(date '+%Y-%m-%d %H:%M:%S')" \
        "$url" \
        "$status" \
        "$http_code" \
        "$response_time" >> "$LOG_FILE"
}

# Read and check websites concurrently
index=0

while IFS= read -r url || [ -n "$url" ]; do

    [[ -z "$url" || "$url" == \#* ]] && continue

    index=$((index + 1))

    check_website "$url" "$index" &

done < "$URL_FILE"

# Wait for all checks
wait

# Display results in original URL order
for ((i=1; i<=index; i++)); do
    cat "$TEMP_DIR/$i"
done

echo ""
echo "Monitoring completed."
echo "Total websites checked: $index"
echo "Logs saved at: $LOG_FILE"
echo "============================================"


