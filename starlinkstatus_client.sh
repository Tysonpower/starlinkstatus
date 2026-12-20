#!/bin/bash
# This script makes Ping tests and sends them to the starlinkstatus.space API
set -euo pipefail
IFS=$'\n\t'

VERSION="1.32"
APIURL="https://starlinkstatus.space/api/v1"
SERVERSURL="https://starlinkstatus.space/api/v1/getservers"

# interval in seconds for low res data (default 900 / 15 minutes)
lr_interval=900

speedtest=false
only_once=false
dishy=false
apikey=""

help() {
    echo "Usage: starlinkstatus.sh -k APIKEY"
    echo "-k | --key        API Key for starlinkstatus.space"
    echo "-s | --speedtest  Enable Speedtest Data, requires speedtest.net cli"
    echo "-d | --dishy      Enable Dishy Data, requires grpcurl"
    echo "-i | --interval   Interval for low-res collection in seconds (default 15 min / 900s)"
    echo "-o | --once       Run only once (simulates old version)"
    echo "-h | --help       Show this Message"
}

# ---- Locking (flock) ----
lock_or_exit() {
    # Prefer /run on Linux; fall back to /tmp if needed
    local lockdir="/run"
    [[ -d "$lockdir" && -w "$lockdir" ]] || lockdir="/tmp"
    local lockfile="$lockdir/$(basename "$0").lock"

    exec 9>"$lockfile"
    if ! flock -n 9; then
        echo "The script is already running (lock: $lockfile)."
        exit 1
    fi
}

# ---- curl hardening ----
curl_json() {
    # Usage: curl_json <url>
    # -f fail on HTTP errors, -s silent, -S show errors, --compressed, timeouts, retry on transient errors
    curl -fsS --compressed \
        --connect-timeout 3 --max-time 8 \
        --retry 2 --retry-delay 1 --retry-connrefused \
        -H "Accept: application/json" \
        "$1"
}

curl_post_json() {
    # Usage: curl_post_json <url> <json>
    curl -fsS --compressed \
        --connect-timeout 3 --max-time 8 \
        --retry 2 --retry-delay 1 --retry-connrefused \
        -H "Content-Type: application/json" \
        -H "Accept: application/json" \
        -X POST \
        --data-binary "$2" \
        "$1"
}

retrive_ping_servers() {
    local body
    if ! body="$(curl_json "$SERVERSURL")"; then
        echo "Error: Could not retrieve server list"
        return 1
    fi

    # Parse servers robustly.
    # Supports either:
    #  1) JSON array: ["1.1.1.1","example.com"]
    #  2) Plain text / whitespace separated: "1.1.1.1 example.com"
    #
    # We store one server per line to avoid word-splitting issues.
    if echo "$body" | jq -e . >/dev/null 2>&1; then
        # JSON input
        if ! SERVERS_NL="$(echo "$body" | jq -r '
            if type=="array" then .[] else empty end
        ' | sed '/^$/d')"; then
            echo "Error: Could not parse server list JSON"
            return 1
        fi
    else
        # Non-JSON input: split on whitespace into lines
        SERVERS_NL="$(echo "$body" | tr -s '[:space:]' '\n' | sed '/^$/d')"
    fi

    if [[ -z "${SERVERS_NL:-}" ]]; then
        echo "Error: Retrieved empty server list"
        return 1
    fi

    echo "Server list successfully retrieved"
}

extract_avg_ping() {
  local output="$1"
  local avg=""

  # GNU/Linux (GNU ping): "rtt min/avg/max/mdev = 10.123/20.456/30.789/1.234 ms"
  if echo "$output" | grep -q "rtt"; then
    avg=$(echo "$output" | awk -F'/' '/rtt/ {print $5}')
  fi

  # macOS/BSD: "round-trip min/avg/max/stddev = 10.123/20.456/30.789/1.234 ms"
  if echo "$output" | grep -q "round-trip"; then
    avg=$(echo "$output" | awk -F'/' '/round-trip/ {print $5}')
  fi

  # Alpine Linux (BusyBox): "round-trip min/avg/max = 10.123/20.456/30.789 ms"
  if echo "$output" | grep -q "round-trip min/avg/max"; then
    avg=$(echo "$output" | awk -F'/' '/round-trip/ {print $4}')
  fi

  # if nothing found use -1
  echo "${avg:-"-1"}"
}

ping_server() {
  local server=$1
  local ping_output=""
  local avg_ping=""

  if ping 127.0.0.1 -c 1 -i 0.2 >/dev/null 2>&1; then
    ping_output=$(ping -4 -W 1 -c 3 -i 0.2 "$server" 2>/dev/null || true)
  else
    ping_output=$(ping -c 3 "$server" 2>/dev/null || true)
  fi

  avg_ping=$(extract_avg_ping "$ping_output")
  echo "${avg_ping:-"-1"}"
}

export -f extract_avg_ping
export -f ping_server

pingservers() {
    parallel --version >/dev/null 2>&1 && echo "Starting ping tests..." || { echo -e "\e[31mError: gnu parallel not found! please install it!\e[0m"; exit 1; }

    retrive_ping_servers

    # Convert SERVERS_NL into a bash array safely (one per line)
    mapfile -t SERVERS < <(printf "%s\n" "$SERVERS_NL")

    echo "Starting Ping Test (Servers: ${#SERVERS[@]})..."

    # parallel ping of servers to save time
    local results=""
    if ! results=$(printf "%s\n" "${SERVERS[@]}" | timeout 30 parallel --no-notice ping_server {}); then
        echo -e "\e[31mError: Could not collect ping data\e[0m"
        return 1
    fi

    # Build ping JSON safely with jq:
    # Create an object mapping server string -> ping number (or -1)
    pingjsn="$(
      jq -n --argjson pings "$(printf "%s\n" "$results" | jq -Rsc 'split("\n")[:-1]')" \
            --argjson srvs  "$(printf "%s\n" "${SERVERS[@]}" | jq -Rsc 'split("\n")[:-1]')" '
        reduce range(0; ($srvs|length)) as $i ({}; . + { ($srvs[$i]): (($pings[$i] // "-1") | tonumber? // -1) })
      '
    )"

    # Optional console output
    for i in "${!SERVERS[@]}"; do
      local s="${SERVERS[$i]}"
      local v
      v="$(echo "$results" | sed -n "$((i+1))p")"
      v="${v:-"-1"}"
      echo "Ping to $s: $v"
    done
}

getgeodata() {
    geojsn="{}"
    # ip-api free endpoint is HTTP only; keep behavior but harden handling
    # If you have a HTTPS provider, swap this URL.
    local body=""
    if ! body="$(curl -fsS --compressed --connect-timeout 3 --max-time 8 \
                 --retry 2 --retry-delay 1 --retry-connrefused \
                 -H "Accept: application/json" \
                 "http://ip-api.com/json/")"; then
        echo -e "\e[31mError: Could not retrieve geo data\e[0m"
        return 1
    fi

    # Validate/normalize JSON; if non-JSON, set {}
    if echo "$body" | jq -e . >/dev/null 2>&1; then
        geojsn="$body"
    else
        geojsn="{}"
    fi
    echo "Geo data successfully retrieved"
}

getdishy() {
  dishstatus="{}"

  if [ "$dishy" == true ]; then
    command -v grpcurl >/dev/null 2>&1 || { echo -e "\e[31mError: grpcurl not found! please install it!\e[0m"; exit 1; }

    echo -n "Collecting dishy data... "
    local start end elapsed out

    start=$(date +%s)

    # If you want a hard stop, keep timeout; otherwise you can remove it.
    if out="$(timeout -k 1s 5s grpcurl -plaintext -emit-defaults \
        -d '{"getStatus":{}}' 192.168.100.1:9200 SpaceX.API.Device.Device/Handle </dev/null 2>/dev/null)"; then

      end=$(date +%s)
      elapsed=$(( end - start ))

      # Validate JSON
      if echo "$out" | jq -e . >/dev/null 2>&1; then
        dishstatus="$out"
        echo "OK (${elapsed}s, $(printf "%s" "$out" | wc -c) bytes)"
      else
        dishstatus="{}"
        echo "OK (${elapsed}s) but non-JSON response (ignored)"
      fi
    else
      end=$(date +%s)
      elapsed=$(( end - start ))
      dishstatus="{}"
      echo "FAILED (${elapsed}s)"
      return 1
    fi
  fi
}

collect_lr() {
    echo "$(date) Starting low-res data collection..."
    pingjsn="{}"
    geojsn="{}"
    dishstatus="{}"
    st="{}"

    if ! pingservers; then
        echo "Ping tests failed - skipping"
        pingjsn="{}"
    fi

    if ! getgeodata; then
        echo "Collecting geo data failed - skipping"
        geojsn="{}"
    fi

    if ! getdishy; then
        echo "Collecting dishy data failed - skipping"
        dishstatus="{}"
    fi

    # Speedtest (optional)
    if [ "$speedtest" == true ]; then
        speedtest -V --accept-license --accept-gdpr >/dev/null 2>&1 && echo "Starting speedtest..." || { echo -e "\e[31mError: Speedtest CLI not found!\e[0m"; exit 1; }
        local out=""
        if out=$(timeout 60 speedtest --accept-license --accept-gdpr -f json 2>/dev/null); then
            if echo "$out" | jq -e . >/dev/null 2>&1; then
                st="$out"
            else
                st="{}"
            fi
        else
            echo -e "\e[31mError: Speedtest failed or timed out after 60 seconds\e[0m"
            st="{}"
        fi
    fi

    # Build payload safely
    local jsndata=""
    jsndata="$(jq -n \
        --arg key "$apikey" \
        --arg version "$VERSION" \
        --argjson geo "$geojsn" \
        --argjson ping "$pingjsn" \
        --argjson speed "$st" \
        --argjson dishyStatus "$dishstatus" \
        '{key:$key, geo:$geo, ping:$ping, speed:$speed, dishyStatus:$dishyStatus, version:($version|tonumber? // $version)}'
    )"

    echo "Uploading lowres... "
    if curl_post_json "$APIURL/lowres" "$jsndata" >/dev/null; then
        echo "Uploading lowres data to api successful"
    else
        echo "Uploading lowres data to api failed"
    fi
}

collect_hr() {
    echo "$(date) Starting high-res data collection..."
    pingjsn="{}"
    dishstatus="{}"

    if ! pingservers; then
        echo "Ping tests failed - skipping"
        pingjsn="{}"
    fi

    if ! getdishy; then
        echo "Collecting dishy data failed - skipping"
        dishstatus="{}"
    fi

    local jsndata=""
    jsndata="$(jq -n \
        --arg key "$apikey" \
        --arg version "$VERSION" \
        --argjson ping "$pingjsn" \
        --argjson dishyStatus "$dishstatus" \
        '{key:$key, ping:$ping, dishyStatus:$dishyStatus, version:($version|tonumber? // $version)}'
    )"

    echo "Uploading highres... "
    if curl_post_json "$APIURL/highres" "$jsndata" >/dev/null; then
        echo "Uploading highres data to api successful"
    else
        echo "Uploading highres data to api failed"
    fi
}

# ---- argument parsing ----
while [ "${1:-}" != "" ]; do
    case "$1" in
        -k|--key)       shift; apikey="${1:-}";;
        -s|--speedtest) speedtest=true;;
        -d|--dishy)     dishy=true;;
        -i|--interval)  shift; lr_interval="${1:-}";;
        -o|--once)      only_once=true;;
        -h|--help)      help; exit 0;;
        *)              help; exit 1;;
    esac
    shift || true
done

# Validate interval
if ! [[ "$lr_interval" =~ ^[0-9]+$ ]] || (( lr_interval <= 0 )); then
    echo "Error: interval must be a positive integer (seconds)."
    exit 1
fi

# Main Script ----------------------------------------------------------------------------------
echo "starlinkstatus.space Client - Version $VERSION"
echo "Interval for low-res collection: $lr_interval"

if [ -z "$apikey" ]; then
    echo "Error: API key not provided (-k / --key)."
    exit 1
fi

# Lock (replaces PIDFILE approach)
lock_or_exit

# if user runs only once mode don't start the loop for timing
if [ "$only_once" == false ]; then
    while true; do
        current_time=$(date +%s)

        # check 15s interval for high-res
        if (( current_time % 15 == 0 )); then
            collect_hr || true
        fi

        # check configured low-res interval
        if (( current_time % lr_interval == 0 )); then
            collect_lr || true
        fi

        sleep 1
    done
else
    echo "Running in 'only once' mode"
    collect_lr
fi
