#!/usr/bin/env bash

SYS_RUN_DIR="${QS_RUN_DIR:-${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/quickshell}"
mkdir -p "$SYS_RUN_DIR"
CACHE_FILE="$SYS_RUN_DIR/sys_fetcher_cache.txt"

# 1. Read instantaneous current values directly from /proc/stat
read -r _ u n s i io ir so st _ < /proc/stat

# Sum rx/tx from the interface actually carrying the default route, not a
# name-prefix guess. The old heuristic (any interface starting with 'e' or
# 'w') would also match VPN tunnels (wg0), Docker/podman veth pairs, or a
# second idle wifi/ethernet interface — any of those being active at the
# same time silently pollutes or double-counts the total, which is exactly
# what "not reliably showing" looks like from the UI (erratic, sometimes
# right, sometimes not). Falls back to the old heuristic only if there's
# genuinely no default route (e.g. fully offline) so the widget doesn't
# just go blank in that case.
DEFAULT_IFACE=$(ip route show default 2>/dev/null | awk '{for (i=1;i<=NF;i++) if ($i=="dev") {print $(i+1); exit}}')
if [ -n "$DEFAULT_IFACE" ]; then
    read -r rx tx <<< "$(awk -v iface="${DEFAULT_IFACE}:" '$1==iface{print $2, $10}' /proc/net/dev)"
else
    read -r rx tx <<< "$(awk -v IGNORECASE=1 '/^ *[ew]/{rx+=$2; tx+=$10} END{print rx, tx}' /proc/net/dev)"
fi
rx=${rx:-0}; tx=${tx:-0}

NOW=$(date +%s%N 2>/dev/null || date +%s000000000)

# 2. Extract previous values from cache
if [ -f "$CACHE_FILE" ]; then
    read -r p_u p_n p_s p_i p_io p_ir p_so p_st p_rx p_tx p_now _ < "$CACHE_FILE"
    # Guard against a corrupted/partial cache line (e.g. this script got
    # killed mid-write on a prior run) leaving fewer fields than expected —
    # an empty p_now would make the arithmetic test below error out and
    # fall through with garbage values instead of cleanly treating this as
    # a fresh first sample.
    if ! [[ "$p_now" =~ ^[0-9]+$ ]]; then
        p_u=0; p_n=0; p_s=0; p_i=0; p_io=0; p_ir=0; p_so=0; p_st=0; p_rx=0; p_tx=0; p_now=0
    fi
else
    p_u=0; p_n=0; p_s=0; p_i=0; p_io=0; p_ir=0; p_so=0; p_st=0; p_rx=0; p_tx=0; p_now=0
fi

# 3. Write new state atomically
_cache_tmp="${CACHE_FILE}.tmp.$$"
echo "$u $n $s $i $io $ir $so $st $rx $tx $NOW" > "$_cache_tmp" && mv -f "$_cache_tmp" "$CACHE_FILE"

# 4. Calculate Deltas
if [ "$p_now" -eq 0 ]; then
    CPU_USAGE=0
    RX_RATE=0
    TX_RATE=0
else
    IDLE1=$p_i; TOTAL1=$((p_u + p_n + p_s + p_i + p_io + p_ir + p_so + p_st))
    IDLE2=$i;   TOTAL2=$((u + n + s + i + io + ir + so + st))
    DIFF_IDLE=$((IDLE2 - IDLE1))
    DIFF_TOTAL=$((TOTAL2 - TOTAL1))

    if [ "$DIFF_TOTAL" -eq 0 ]; then CPU_USAGE=0; else CPU_USAGE=$(( 100 * (DIFF_TOTAL - DIFF_IDLE) / DIFF_TOTAL )); fi

    # Consolidated single awk computation for network rates
    read -r RX_RATE TX_RATE <<< "$(awk -v now="$NOW" -v pnow="$p_now" -v rx="$rx" -v prx="$p_rx" -v tx="$tx" -v ptx="$p_tx" '
        BEGIN {
            tdiff = (now - pnow) / 1000000000
            if (tdiff > 0) {
                rxr = (rx - prx) / tdiff; if (rxr < 0) rxr = 0
                txr = (tx - ptx) / tdiff; if (txr < 0) txr = 0
                printf "%d %d\n", rxr, txr
            } else {
                print "0 0"
            }
        }
    ')"
fi

# --- RAM Calculation (Snapshot) ---
while IFS=":" read -r key val; do
    case "$key" in
        MemTotal)
            val="${val//[[:space:]]/}"
            TOTAL_MEM="${val%kB}"
            ;;
        MemAvailable)
            val="${val//[[:space:]]/}"
            AVAIL_MEM="${val%kB}"
            ;;
    esac
done < /proc/meminfo
USED_MEM=$((TOTAL_MEM - AVAIL_MEM))
RAM_PCT=$(( 100 * USED_MEM / TOTAL_MEM ))
RAM_GB_INT=$(( USED_MEM * 10 / 1048576 ))
RAM_GB="$(( RAM_GB_INT / 10 )).$(( RAM_GB_INT % 10 ))"

# --- Temperature Calculation (Snapshot) ---
TEMP_NODE="$SYS_RUN_DIR/hwmon_temp_path.txt"
TEMP_RAW=""

# 1. Fast path: read directly from cached valid sensor node
if [ -f "$TEMP_NODE" ]; then
    read -r cached_node < "$TEMP_NODE" 2>/dev/null || true
    if [ -n "$cached_node" ] && [ -f "$cached_node" ]; then
        read -r TEMP_RAW < "$cached_node" 2>/dev/null || true
    fi
fi

# 2. Discovery path: run only on first boot or if cached node went missing
if [ -z "$TEMP_RAW" ]; then
    for hwmon in /sys/class/hwmon/hwmon*; do
        if [ -f "$hwmon/name" ]; then
            read -r hwmon_name < "$hwmon/name" 2>/dev/null || continue
            if [[ "$hwmon_name" =~ ^(coretemp|k10temp|zenpower|cpu_thermal|bcm2835_thermal)$ ]]; then
                if [ -f "$hwmon/temp1_input" ]; then
                    read -r TEMP_RAW < "$hwmon/temp1_input" 2>/dev/null || true
                    echo "$hwmon/temp1_input" > "$TEMP_NODE"
                    break
                fi
            fi
        fi
    done
fi

if [ -z "$TEMP_RAW" ]; then
    for tz in /sys/class/thermal/thermal_zone*; do
        if [ -f "$tz/type" ]; then
            read -r tz_type < "$tz/type" 2>/dev/null || continue
            if [[ "$tz_type" =~ ^(x86_pkg_temp|cpu_thermal|cpu-thermal)$ ]]; then
                read -r TEMP_RAW < "$tz/temp" 2>/dev/null || true
                echo "$tz/temp" > "$TEMP_NODE"
                break
            fi
        fi
    done
fi

if [ -z "$TEMP_RAW" ]; then
    if [ -f /sys/class/hwmon/hwmon0/temp1_input ]; then
        read -r TEMP_RAW < /sys/class/hwmon/hwmon0/temp1_input 2>/dev/null || true
    elif [ -f /sys/class/thermal/thermal_zone0/temp ]; then
        read -r TEMP_RAW < /sys/class/thermal/thermal_zone0/temp 2>/dev/null || true
    else
        TEMP_RAW=0
    fi
fi

if [ "$TEMP_RAW" -gt 1000 ]; then TEMP=$((TEMP_RAW / 1000)); else TEMP=$TEMP_RAW; fi

# --- Output formatted string ---
echo "$CPU_USAGE|$RAM_PCT|$RAM_GB|$TEMP|$RX_RATE|$TX_RATE"
