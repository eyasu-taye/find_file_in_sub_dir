#!/usr/bin/env bash
# Usage: ./find_file.sh hosts.txt /remote/path 'pattern' [logfile]
# Example: ./find_file.sh hosts.txt /var/log '*.log'

USER="username"
PASS="password"
HOSTS_FILE="${1:-hosts.txt}"
REMOTE_DIR="${2:-/}"
PATTERN="${3:-'*'}"
LOGFILE="${4:-find_verbose.log}"
TIMEOUT=5
MAX_PARALLEL=50   # Number of hosts to check in parallel

# Check prerequisites
if [[ ! -f "$HOSTS_FILE" ]]; then
  echo "❌ Hosts file not found: $HOSTS_FILE" >&2
  exit 1
fi

if ! command -v sshpass >/dev/null; then
  echo "❌ sshpass not installed. Install with: sudo apt install sshpass" >&2
  exit 1
fi

echo "🔍 Recursively searching for '$PATTERN' in '$REMOTE_DIR' across all hosts (up to $MAX_PARALLEL in parallel)..."
echo "------------------------------------------------------" | tee "$LOGFILE"

# Semaphore to limit parallel jobs
wait_for_jobs() {
  local running_jobs
  while :; do
    running_jobs=$(jobs -rp | wc -l)
    (( running_jobs < MAX_PARALLEL )) && break
    sleep 0.5
  done
}

# Parallel search function
search_host() {
  local host="$1"
  local logfile="$2"
  host="${host%%#*}"
  host="$(echo "$host" | xargs)"
  [[ -z "$host" ]] && return

  {
    echo "🖥️  Checking host: $host" | tee -a "$logfile"

    result=$(sshpass -p "$PASS" ssh -o StrictHostKeyChecking=no -o ConnectTimeout=$TIMEOUT \
      "$USER@$host" "find '$REMOTE_DIR' -type f -iname '$PATTERN' 2>/dev/null" 2>&1)

    if [[ $? -ne 0 ]]; then
      echo "⚠️  SSH or command failed on $host." | tee -a "$logfile"
    elif [[ -n "$result" ]]; then
      echo "✅ Found on $host:" | tee -a "$logfile"
      echo "📂 Found file path(s):" | tee -a "$logfile"
      echo "$result" | tee -a "$logfile"
      echo "------------------------------------------------------" | tee -a "$logfile"
      echo "$host" >> .found_hosts.tmp
      echo "$result" >> .found_paths.tmp
    else
      echo "❌ No match on $host" | tee -a "$logfile"
      echo "------------------------------------------------------" | tee -a "$logfile"
    fi
  } &
}

# Cleanup temp files
rm -f .found_hosts.tmp .found_paths.tmp

# Launch parallel searches
mapfile -t hosts_array < "$HOSTS_FILE"
for host in "${hosts_array[@]}"; do
  wait_for_jobs
  search_host "$host" "$LOGFILE"
done

# Wait for all background jobs to complete
wait

# Summary section
if [[ -s .found_hosts.tmp ]]; then
  echo "🎯 Search completed — matches found on the following hosts:" | tee -a "$LOGFILE"
  sort -u .found_hosts.tmp | tee -a "$LOGFILE"
  echo ""
  echo "📍 Detailed file paths of found files:" | tee -a "$LOGFILE"
  sort -u .found_paths.tmp | tee -a "$LOGFILE"
else
  echo "🚫 No files matching '$PATTERN' found on any host." | tee -a "$LOGFILE"
fi

# Cleanup temp files
rm -f .found_hosts.tmp .found_paths.tmp



