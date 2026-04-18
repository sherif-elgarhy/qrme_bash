#!/usr/bin/env bash

# ------------------------------#
#    QRMe: QR Sharing Tool      #
#      By: Sherif Elgarhy       #
# ------------------------------#

# Prevent sourcing (safety check)
  if (return 0 2>/dev/null); then
    echo "⚠️  This script should not be sourced. Please run it with './qrme'"
    return 1
  fi

# Ensure bash is available
  if [ -z "$BASH_VERSION" ]; then
    echo "⚠️  Please run this script with Bash."
    exit 1
  fi

detect_platform() {
  if [ -n "$TERMUX_VERSION" ] || [[ "$HOME" == *com.termux* ]]; then
    echo "termux"
  elif [ -n "$PROOT_DISTRO_NAME" ]; then
    echo "proot-distro"
  elif [[ -r /system/build.prop ]] && grep -q "ro.build.version.sdk" /system/build.prop; then
    echo "android"
  elif [[ "$OSTYPE" == "linux-android" ]]; then
    echo "android"
  elif [[ "$(uname -s)" == "Linux" ]]; then
    echo "linux"
  elif [[ "$(uname -s)" == "Darwin" ]]; then
    echo "darwin"
  else
    echo "unknown"
  fi
}

check_dependencies() {
  local platform cmd

  echo "🧪  Checking essential dependencies..."
  dependencies=(qrencode busybox ip lsof fuser flock cloudflared w3m zip pdfinfo)

  declare -A PKG_MAP_TERMUX=(
    [qrencode]="libqrencode"
    [ip]="iproute2"
    [fuser]="proot"
    [flock]="util-linux"
    [pdfinfo]="poppler"
  )

  declare -A PKG_MAP_APT=(
    [ip]="iproute2"
    [fuser]="psmisc"
    [flock]="util-linux"
    [pdfinfo]="poppler-utils"
  )

  declare -A PKG_MAP_BREW=(
    [pdfinfo]="poppler"
    [fuser]="psmisc"
    [ip]="iproute2mac"
    [flock]="flock"
  )

  platform="$(detect_platform)"
  echo "📟  Running on $platform"

  local missing=()
  local packages=()

  # One clean loop to gather all missing dependencies and map them
  for cmd in "${dependencies[@]}"; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
      missing+=("$cmd")
      case "$platform" in
        termux) packages+=("${PKG_MAP_TERMUX[$cmd]:-$cmd}") ;;
        linux)  packages+=("${PKG_MAP_APT[$cmd]:-$cmd}") ;;
        darwin) packages+=("${PKG_MAP_BREW[$cmd]:-$cmd}") ;;
        *)      packages+=("$cmd") ;;
      esac
    fi
  done

  # Done checking, now process result
  if [ ${#missing[@]} -eq 0 ]; then
    echo "✅  All dependencies are available."
    return 0
  fi

  echo "⚠️  Missing dependencies:"
  for cmd in "${missing[@]}"; do
    echo "  - $cmd"
  done

  case "$platform" in
    termux)
      echo "📟  Termux detected."
      echo "❓  Auto-install missing packages? [Y/n]"
      read -rp "➤ " reply
      if [[ "$reply" =~ ^[Yy]$ || -z "$reply" ]]; then
        if pkg update && pkg install -y "${packages[@]}"; then
          echo "✅  Dependencies installed successfully."
          return 0
        fi
        echo "❌  Failed to install dependencies!"
      fi
      echo "❌  Cannot proceed without required tools. Exiting."
      ;;
    android)
      echo -e "\n📱  Android detected (outside Termux)"
      echo "  This script requires a proper shell environment."
      echo "  ➤ Install Termux from F-Droid:"
      echo "    https://f-droid.org/packages/com.termux/"
      ;;
    linux)
      echo -e "\n🐧  Linux detected"
      echo "  Use your package manager (APT shown below):"
      echo "  sudo apt install ${packages[*]}"
      ;;
    darwin)
      echo -e "\n🍏  macOS detected"
      echo "  Use Homebrew:"
      echo "  brew install ${packages[*]}"
      ;;
    *)
      echo "❓  Unknown platform. Please install manually:"
      echo "  ${missing[*]}"
      ;;
  esac
  exit 1 # Final exit for any failure
}

set_home() {
  local dir platform shared

  dir="$1"
  platform=$(detect_platform)
  BASE_DIR="$HOME"
  shared="$HOME/storage/shared"

  echo "🏠  Setting up working directory..."

  case "$platform" in
    termux)

      # Check if shared storage exists
      if [ ! -d "$shared" ]; then
        echo "📂  Shared storage not accessible. Trying to enable it..."
        termux-setup-storage
        sleep 2
      fi

      if [ -d "$shared" ]; then
        BASE_DIR="$shared" # Global variable to start nnn or dialog later
        WORK_DIR="$shared/$dir"
        echo "📁  Using Termux shared storage: $WORK_DIR"
      else
        WORK_DIR="$HOME/$dir"
        echo "⚠️  Shared storage unavailable. Falling back to: $WORK_DIR"
      fi
      ;;
    *)
      WORK_DIR="$HOME/$dir"
      echo "📁  Using home directory: $WORK_DIR"
      ;;
  esac

  if ! mkdir -p "$WORK_DIR"; then
    echo "❌  Failed to create '$WORK_DIR'"
    exit 1
  fi
}

_msg() {
  local message="$1"
  if [[ "${USE_DIALOG:-}" == "true" && -t 1 ]]; then
    ui_msgbox "$message"
  else
    echo "$message" >&2
  fi
}

enter_or_create() {
  local dir="$1"

  if [[ -z "$dir" ]]; then
    _msg "❌  Directory name is empty."
    return 1
  fi

  if mkdir -p "$dir" && cd "$dir"; then
    return 0
  else
    _msg "❌  Failed to create directory: $dir"
    return 1
  fi
}

prepare_workspace() {
  # ---- GLOBALS
  # shellcheck source=/dev/null

  WIFI_DIR="$WORK_DIR/wifi"
  WEBSITE_DIR="$WORK_DIR/websites"

  LOCATION_DIR="$WORK_DIR/location"
  PHONE_DIR="$WORK_DIR/phones"
  CONTACTS_DIR="$WORK_DIR/contacts"
  CALENDAR_DIR="$WORK_DIR/calendar"

  EMAIL_DIR="$WORK_DIR/email"
  SOCIAL_DIR="$WORK_DIR/social"

  CLIPBOARD_DIR="$WORK_DIR/clipboard"

  PDF_DIR="$WORK_DIR/pdf"
  PDF_STORE="$PDF_DIR/store"
  FILES_DIR="$WORK_DIR/share_box"
  DECODE_DIR="$WORK_DIR/decode"

  ICONS_DIR="$WORK_DIR/icons"

  TRY_PORTS=(8091 8092 8093 8094 8095 8096 8097 8098 8099 8100)


  URL=""
  WS_URL=""
  SERVER_INFO_FILE="server.cfg"
  SERVER_LOG_FILE="server.log"
  CLOUD_LOG_FILE="cloud.log"
  CUSTOM_LIST="$WORK_DIR/custom_servers_list.txt"

  PYTHON_FILES_SCRIPT="$HOME/dynamic_files_server.py"
  PYTHON_PDF_SCRIPT="$HOME/dynamic_pdf_server.py"
  PYTHON_CHAT_SCRIPT="$HOME/chat_server.py"

  PAUSE_DISABLED=false

  enter_or_create "$WORK_DIR" || return 1
  touch .nomedia
}

setup_environment() {
  clear
  check_dependencies
  set_home "QRMe"
  prepare_workspace
}

#################################

pause() {
  echo ""
  [[ "$PAUSE_DISABLED" == "true" ]] && return
  read -rp "🔁  Press Enter to continue..."
  echo ""
}

invalid() {
  echo "❗  Invalid option. Please try again."
}

#################################

validate_dirs() {
  declare -A seen=()
  local valid=()

  for dir in "$@"; do
    # Normalize Termux shared storage path
    [[ "$dir" == "/data/data/com.termux/files/home/storage/shared" ]] && \
      dir="/storage/emulated/0"

    if [[ -d "$dir" && -z "${seen[$dir]}" ]]; then
      valid+=("$dir")
      seen["$dir"]=1
    elif [[ ! -d "$dir" ]]; then
      echo "⚠️  Skipping invalid directory: $dir" >&2
    fi
  done

  # Print one directory per line
  for d in "${valid[@]}"; do
    echo "$d"
  done
}

find_files() {
  local dir="$1"
  local pattern="$2"

  [[ ! -d "$dir" ]] && echo "❗️  Directory is not valid" && return 1
  [[ -z "$pattern" ]] && echo "❗️  No pattern provided" && return 1

  if [[ "$dir" == "/storage/emulated/0" ]]; then
    find "$dir" -maxdepth 2 -type f -name "$pattern" 2>/dev/null
  else
    find "$dir" -type f -name "$pattern" 2>/dev/null
  fi
}

source_if_safe() {
  local file="$1"
  # Validate the file content
  while IFS= read -r line; do
    # Skip empty lines or comments
    [[ -z "$line" || "$line" =~ ^# ]] && continue

    # Allow only VAR=number format (no spaces, no extra chars)
    if ! [[ "$line" =~ ^[a-zA-Z_][a-zA-Z0-9_]*=[0-9]*$ ]]; then
      echo "❌  Unsafe line detected in $file: $line"
      return 1
    fi
  done < "$file"

  # Safe to source
  source "$file"
}

refresh_custom_server_list() {
  [[ ! -f "$CUSTOM_LIST" ]] && return 0

  echo ""
  echo "🔄  Refreshing custom servers list"
  local updated_list=()
  local removed_list=()
  local info_file spid

  while IFS= read -r line; do
    info_file="$line/$SERVER_INFO_FILE"

    if [[ -f "$info_file" ]]; then
      if ! source_if_safe "$info_file"; then
	echo "⚠️  Skipping unsafe info file: $info_file"
	removed_list+=("$line")
	continue
      fi

      if [[ -n "$spid" && "$spid" =~ ^[0-9]+$ ]] && ps -p "$spid" > /dev/null 2>&1; then
	updated_list+=("$line")
	continue;
      fi
    fi
    removed_list+=("$line")
  done < "$CUSTOM_LIST"

  # Rewrite list with only active entries
  {
    for entry in "${updated_list[@]}"; do
      echo "$entry"
    done
  } > "$CUSTOM_LIST"

  # Optional: report removed entries
  if [[ ${#removed_list[@]} -gt 0 ]]; then
    echo "🧹  Removed stopped servers from custom list:"
    printf '❌  %s\n' "${removed_list[@]}"
  fi
}

wait_pid() {
  local pid="$1"
  local timeout="${2:-10}" # default 10 seconds
  local elapsed=0

  while kill -0 "$pid" 2>/dev/null; do
    sleep 0.5
    (( elapsed += 1 ))
    if (( elapsed >= timeout * 2 )); then
      echo "⏳ Timeout waiting for PID $pid"
      return 1
    fi
  done
}

kill_pid() {
  local pid="$1"
  local label="$2"
  local dir="$3"

  [[ -z "$pid" ]] && echo "⚠️  No PID provided to kill" && return 1

  [[ ! "$pid" =~ ^[0-9]+$ ]] && echo "⚠️  Invalid PID $pid" && return 1

  if ps -p "$pid" > /dev/null 2>&1; then
    kill "$pid" 2>/dev/null || kill -9 "$pid" 2>/dev/null

    if ! wait_pid "$pid"; then
      echo "❌  Failed to confirm termination of $label PID $pid"
      return 1
    fi
    echo "🛑  Killed $label PID $pid"
  else
    echo "📢  $label PID $pid already not running"
  fi

  # Cleanup if killed and $dir was given
  if [[ -n "$dir" ]]; then
    echo "🧹  Cleaning up $dir"
    rm -f \
      "$dir/$SERVER_INFO_FILE" \
      "$dir/$SERVER_LOG_FILE" \
      "$dir/$CLOUD_LOG_FILE" \
      "$dir/${dir##*/}.url" \
      "$dir/${dir##*/}.png" \
      "$dir/index.html" \
      "$dir/favicon.ico" 2>/dev/null
    echo "✨  Cleanup complete  ✨"
    echo ""
  fi
  return 0
}

scan_workspace() {
  local pattern="$1"
  shift
  local dirs=("$@")  # optional list of directories to scan

  if [[ ${#dirs[@]} -eq 0 ]]; then
    # No dirs passed, scan WORK_DIR + CUSTOM_LIST
    [[ -d "$WORK_DIR" ]] && dirs+=("$WORK_DIR")

    if [[ -f "$CUSTOM_LIST" ]]; then
      while IFS= read -r path; do
        [[ -z "$path" || "$path" =~ ^# ]] && continue
        [[ -d "$path" ]] && dirs+=("$path")
      done < "$CUSTOM_LIST"
    fi
  fi

  found_files=()

  echo ""
  echo "🔍  Scanning for servers files in:"
  for dir in "${dirs[@]}"; do
    echo "📂  $dir"
    mapfile -t found_files < <(find_files "$dir" "$pattern")
  done
  echo ""
}

safe_cleanup() {
  echo "🧹  Cleaning up ..."

  local root_dirs=("$@")
  echo "🔍  Scanning for servers info files"
  scan_workspace "$SERVER_INFO_FILE" "${root_dirs[@]}" || return 1

  if [[ ${#found_files[@]} -eq 0 ]]; then
    echo "✅  No server info files found"
    refresh_custom_server_list
    return
  fi

  local stale_count=0
  local active_count=0
  local orphaned_count=0

  for info_file in "${found_files[@]}"; do
    local spid tpid port dir
    local server_running=false
    local tunnel_running=false

    if ! source_if_safe "$info_file"; then
      echo "⚠️  Skipping unsafe info file: $info_file"
      continue
    fi

    dir=$(dirname "$info_file")

    [[ -n "$spid" && "$spid" =~ ^[0-9]+$ ]] && ps -p "$spid" > /dev/null 2>&1 && server_running=true
    [[ -n "$tpid" && "$tpid" =~ ^[0-9]+$ ]] && ps -p "$tpid" > /dev/null 2>&1 && tunnel_running=true

    if $server_running; then
      echo "🟢  Skipping active server:"
      echo "    📁  $dir"
      echo "    🆔  (PID: $spid)"
      ((active_count++))
      continue
    elif $tunnel_running; then
      echo "🛑  Killing Orphaned tunnel found in: $dir (PID: $tpid)"
      kill_pid "$tpid" "Orphan Tunnel" "$dir"
      ((orphaned_count++))
      continue
    fi

    echo "🧼  Removing stale server in: $dir"
    rm -f \
      "$dir/$SERVER_INFO_FILE" \
      "$dir/$SERVER_LOG_FILE" \
      "$dir/$TUNNEL_LOG_FILE" \
      "$dir/${dir##*/}.url" \
      "$dir/${dir##*/}.png" \
      "$dir/index.html" \
      "$dir/favicon.ico" 2>/dev/null
    ((stale_count++))
  done

  refresh_custom_server_list

  echo ""
  echo "📊  Cleanup Summary:"
  echo "🟢  Active servers skipped: $active_count"
  echo "🧼  Stale servers cleaned : $stale_count"
  echo "🚫  Orphan tunnels removed: $orphaned_count"
  echo "✨  Cleanup complete  ✨"
}

trap safe_cleanup  EXIT INT TERM ERR

manage_servers() {
  local auto_kill=false
  local root_dirs=()

  # Validate directories passed as args, store in array safely
  mapfile -t root_dirs < <(validate_dirs "$@")

  [[ ${#root_dirs[@]} -gt 0 ]] && auto_kill=true

  while true; do
    # Scan info files in root_dirs or defaults inside scan_workspace
    echo "🔍  Scanning for servers info files"
    scan_workspace "$SERVER_INFO_FILE" "${root_dirs[@]}" || return 1

    if [[ ${#found_files[@]} -eq 0 ]]; then
      echo "✅  No server info files found"
      return
    fi


    local dirs=() lines=() spids=() tpids=() ports=()
    local count=0

    for info_file in "${found_files[@]}"; do
      local dir spid tpid port tunnel
      local server_running=false
      local tunnel_running=false

      dir=$(dirname "$info_file")
      # Load server info (safe source)
      if ! source_if_safe "$info_file"; then
        echo "⚠️  Skipping unsafe info file: $info_file"
        continue
      fi

      # Check server and tunnel
      if [[ -n "$spid" && "$spid" =~ ^[0-9]+$ ]] && ps -p "$spid" > /dev/null 2>&1; then
	server_running=true
      fi

      if [[ -n "$tpid" && "$tpid" =~ ^[0-9]+$ ]] && ps -p "$tpid" > /dev/null 2>&1; then
	tunnel_running=true
        tunnel="🌐 TPID: $tpid"
      else
	tunnel=""
      fi

      if $server_running; then
        ((count++))
        dirs+=("$dir")
        spids+=("$spid")
        tpids+=("$tpid")
        ports+=("$port")
        lines+=("[$count] 📂 Path: $dir")
        lines+=("    🔌 Port: $port  🆔 SPID: $spid  $tunnel")
      elif $tunnel_running; then
        ((count++))
        dirs+=("$dir")
        spids+=("")
        tpids+=("$tpid")
        ports+=("$port")
        lines+=("[$count] 🌐 Tunnel-only 📂 Path: $dir")
        lines+=("    🔌 Port: $port  $tunnel")
      fi
    done

    echo ""
    if (( count == 0 )); then
      printf "🟢  No active Servers or Tunnels found  🟢\n"
      return
    fi

    echo "=========================================="
    echo "🖥️  $count active Server(s) / Tunnel(s) running"
    echo "=========================================="
    echo ""

    for line in "${lines[@]}"; do
      echo "$line"
    done

    local input
    if [[ "$auto_kill" == true ]]; then
      input="all"
    else
      echo ""
      echo "💀  Choose what to terminate:"
      echo "🔢  • Enter numbers separated by space to kill selected (e.g. 1 2 4)"
      echo "💣  • Type 'all' to kill all running servers and tunnels"
      echo "❌  • Type 'q' to quit without killing anything"
      echo ""
    fi

    while true; do
      read -rp "👉  [numbers / 'all' / q] Your choice >> " input
      input="${input,,}" # Convert to lower case

      case "$input" in
	q)
	  echo "🚪  Exiting Servers Managment Tool..."
          return ;;

	all)
	  echo "🔥  Killing all $count servers / tunnels in ${root_dirs[@]}"

	  for i in "${!spids[@]}"; do
            [[ -n "${spids[$i]}" ]] && kill_pid "${spids[$i]}" "Server" "${dirs[$i]}"
	  done

	  for i in "${!tpids[@]}"; do
	    [[ -n "${tpids[$i]}" ]] && kill_pid "${tpids[$i]}" "Tunnel" "${dirs[$i]}"
	  done

	  printf "✅  All servers in chosen destination killed and cleaned.\n"
	  return ;;

	*)
	  local valid
	  for num in $input; do
	    if [[ "$num" =~ ^[0-9]+$ ]] && (( num >= 1 && num <= count )); then
	      i=$((num - 1))
	      [[ -n "${spids[$i]}" ]] && kill_pid "${spids[$i]}" "Server" "${dirs[$i]}"
	      [[ -n "${tpids[$i]}" ]] && kill_pid "${tpids[$i]}" "Tunnel" "${dirs[$i]}"
	      valid=true
	    else
	      echo "❗️  Invalid selection: $num"
	    fi
	  done

	  if $valid; then
	    printf "🔄  Rechecking active servers...\n"
	    break
	  fi ;;
      esac
    done
  done
}

server_analytics() {
  echo ""
  echo "🔍  Scanning entire workspace for server log files"

  # Scan for server log files, populates found_files array
  scan_workspace "$SERVER_LOG_FILE" || return 1

  if [[ ${#found_files[@]} -eq 0 ]]; then
    echo "✅  No server log files found"
    return
  fi

  echo "📜  Available server logs :"
  for i in "${!found_files[@]}"; do
    local dir info_file port spid tpid tunnel server

    dir=$(dirname "${found_files[$i]}")
    info_file="$dir/$SERVER_INFO_FILE"

    # If server info file exists, source it safely
    if [[ -f "$info_file" ]]; then
      if ! source_if_safe "$info_file"; then
        echo "⚠️  Skipping unsafe info file: $info_file"
        continue
      fi
    fi

    port=${port:-"?"}
    spid=${spid:-"?"}
    [[ -n "$tpid" ]] && tunnel="TPID: $tpid" || tunnel=""

    # Check if pids are running
    if [[ -n "$spid" && "$spid" =~ ^[0-9]+$ ]] && ps -p "$spid" > /dev/null 2>&1; then
      server="🟢 SPID: $spid"
    else
      server="🔴 SPID: $spid"
    fi

    if [[ -n "$tunnel" && "$tpid" =~ ^[0-9]+$ ]] && ps -p "$tpid" > /dev/null 2>&1; then
      tunnel="🟢 TPID: $tpid"
    else
      tunnel="🔴 TPID: $tpid"
    fi

    # Print info
    printf "  %2d) 📜 %s\n" "$((i+1))" "${found_files[$i]}"
    printf "      🔌 Port: %s    %s    %s\n" "$port" "$server" "$tunnel"
  done

  echo ""
  while true; do
    read -rp "👉  Select a log file [1-${#found_files[@]}] or type Q to quit: " choice
    if [[ "$choice" =~ ^[0-9]+$ ]] && (( choice >= 1 && choice <= ${#found_files[@]} )); then
      selected_log="${found_files[$((choice-1))]}"
      break
    elif [[ "${choice,,}" = q ]]; then
      echo "🚪  Exiting Servers Analytics Tool..."
      return
    else
      invalid
    fi
  done

  # Regexes are format-agnostic so they work on both Common Log Format
  # (Python era) and busybox httpd -v output.
  local re_ip='([0-9]{1,3}\.){3}[0-9]{1,3}'
  local re_method='\b(GET|POST|HEAD|PUT|DELETE|OPTIONS|PATCH)\b'

  while true; do
    echo ""
    echo "📜  $selected_log"
    echo ""
    echo "1)  📊  Overview (totals + breakdown)"
    echo "2)  📥  Top requested paths"
    echo "3)  🌍  Top visitor IPs"
    echo "4)  🧭  HTTP methods breakdown"
    echo "5)  🚦  Status-code breakdown"
    echo "6)  ⏱️   Requests per hour"
    echo "7)  📜  View full log"
    echo "8)  📡  Tail log (live)"
    echo "Q)  ❌  Quit & return"
    echo ""

    read -rp "📌 Your choice: " action

    case "$action" in
      1)
        local lines total_ips total_reqs
        lines=$(wc -l < "$selected_log" 2>/dev/null || echo 0)
        total_ips=$(grep -oE "$re_ip" "$selected_log" 2>/dev/null | sort -u | wc -l)
        total_reqs=$(grep -cE "$re_method" "$selected_log" 2>/dev/null)
        echo "📊  Overview"
        printf '  📄  Log lines:       %s\n' "$lines"
        printf '  🧭  Total requests:  %s\n' "$total_reqs"
        printf '  🌍  Unique IPs:      %s\n' "$total_ips"
        echo ""
        echo "  🚦  Top status codes:"
        grep -oE '\b[1-5][0-9]{2}\b' "$selected_log" 2>/dev/null \
          | sort | uniq -c | sort -nr | head -5 | sed 's/^/     /'
        echo ""
        echo "  🧭  Method mix:"
        grep -oE "$re_method" "$selected_log" 2>/dev/null \
          | sort | uniq -c | sort -nr | sed 's/^/     /'
        ;;
      2)
        echo "📥  Top requested paths:"
        grep -oE "$re_method"' +[^ "]+' "$selected_log" 2>/dev/null \
          | awk '{print $2}' | sort | uniq -c | sort -nr | head -20
        ;;
      3)
        echo "🌍  Top visitor IPs:"
        grep -oE "$re_ip" "$selected_log" 2>/dev/null \
          | sort | uniq -c | sort -nr | head -20
        ;;
      4)
        echo "🧭  HTTP methods:"
        grep -oE "$re_method" "$selected_log" 2>/dev/null \
          | sort | uniq -c | sort -nr
        ;;
      5)
        echo "🚦  Status codes:"
        grep -oE '\b[1-5][0-9]{2}\b' "$selected_log" 2>/dev/null \
          | sort | uniq -c | sort -nr
        ;;
      6)
        echo "⏱️  Requests per hour:"
        grep -oE '[0-9]{2}:[0-9]{2}:[0-9]{2}' "$selected_log" 2>/dev/null \
          | awk -F: '{print $1":00"}' | sort | uniq -c
        ;;
      7)
        echo "📜  Full log:"
        less "$selected_log"
        ;;
      8)
        echo "📡  Live view (Ctrl+C to stop):"
        tail -f "$selected_log"
        ;;
      Q|q)
        echo "🚪  Exiting Servers Analytics Tool..."
        return
        ;;
      *)
        invalid
        ;;
    esac
  done
}

get_mode() {
  local mode
  while true; do
    # Redirect all prompts and messages to stderr (>&2)
    {
      echo -e "\e[1m"
      echo -e "📤  Choose Sharing Mode"
      echo -e "============================\e[0m"
      echo -e "1) 🏠  Local Wi-Fi"
      echo -e "2) 📶  Local Hotspot"
      echo -e "3) 🌍  Public via cloudflared"
      echo -e ""
      echo -e "Q) ❌  Quit and return"
      echo ""
      read -rp "👉  Enter choice: " mode
    } >&2

    case "${mode,,}" in
      1)  echo "wifi" && return 0 ;;
      2)  echo "hotspot" && return 0;;
      3)  echo "public" && return 0 ;;
      q)  echo "❌  Cancelled by user" && return 1 ;;
      *)
        invalid >&2 ;;   # invalid message function to stderr
    esac
  done
}

test_port() {
  local port="$1"

  echo "🔎  Testing port $port..." >&2

  # Try to kill any process using the port
  if command -v fuser >/dev/null 2>&1; then
    fuser -k "${port}/tcp" >/dev/null 2>&1 || true
  elif command -v lsof >/dev/null 2>&1; then
    local pids
    pids=$(lsof -ti tcp:"$port" 2>/dev/null)
    [[ -n "$pids" ]] && echo "$pids" | xargs -r kill -9
  fi

  sleep 0.5

  # Launch a lightweight test HTTP server on the port
  busybox httpd -f -p "$port" -h "$(pwd)" >/dev/null 2>&1 &
  local spid=$!
  sleep 1

  if ! ps -p "$spid" > /dev/null 2>&1; then
    echo "❌  Port $port is blocked or busy" >&2
    return 1
  fi

  # Clean up test server
  kill "$spid" >/dev/null 2>&1 && wait "$spid" 2>/dev/null

  echo "✅  Port $port is available" >&2
  echo "$port"
}

get_port() {
  local port=""

  # If argument is provided, test it directly
  if [ -n "$1" ]; then
    port=$(test_port "$1") || return 1
    echo "$port"; return 0
  fi

  # Try to find an available port from TRY_PORTS array
  for p in "${TRY_PORTS[@]}"; do
    if port=$(test_port "$p"); then
      echo "$port"; return 0
    fi
  done

  echo "❌  No free ports available in default list." >&2
  return 1
}

get_ip() {
  local mode="$1"
  local override_ip="$2"

  local ip_file="$WORK_DIR/${mode}_previous_ips.txt"
  local fail_file="$WORK_DIR/${mode}_failed_ips.txt"
  local -a default_hotspot_ips=("192.168.43.1" "192.168.4.1" "192.168.50.1" "192.168.0.1" "192.168.225.1")
  local -a candidate_ips=() bad_ips=()

  echo "🌐  Resolving IP address (mode: $mode)" >&2

  if [[ "$mode" == "hotspot" ]]; then
    echo "📶  Enable your hotspot and connect the device." >&2
  elif [[ "$mode" == "wifi" ]]; then
    echo "📶  Connect your device to WiFi." >&2
  else
    echo "❗️  Unknown mode: $mode" >&2
    return 1
  fi

  read -rp $'\n🔄  Press Enter after connecting: ' >&2

  # Handle static override
  if [[ "$override_ip" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]]; then
    if ping -c 1 -W 1 "$override_ip" >/dev/null 2>&1; then
      echo "$override_ip"
      return 0
    else
      echo "❌  Override IP $override_ip unreachable." >&2
    fi
  fi

  # Load known and failed IPs
  [[ -f "$ip_file" ]] && mapfile -t candidate_ips < "$ip_file"
  [[ "$mode" == "hotspot" && -f "$fail_file" ]] && mapfile -t bad_ips < "$fail_file"

  # Add defaults for hotspot
  [[ "$mode" == "hotspot" ]] && candidate_ips+=("${default_hotspot_ips[@]}")

  # Filter out failed IPs for hotspot
  if [[ "$mode" == "hotspot" && "${#bad_ips[@]}" -gt 0 ]]; then
    candidate_ips=($(printf "%s\n" "${candidate_ips[@]}" | grep -vxFf "$fail_file"))
  fi

  # Deduplicate IP list
  candidate_ips=($(printf "%s\n" "${candidate_ips[@]}" | awk '!seen[$0]++'))

  local ip=""
  for test_ip in "${candidate_ips[@]}"; do
    echo "🔎  Trying $test_ip..." >&2
    if ping -c 1 -W 1 "$test_ip" &>/dev/null; then
      ip="$test_ip"
      echo "✅  Found IP: $ip" >&2
      break
    else
      [[ "$mode" == "hotspot" ]] && echo "$test_ip" >> "$fail_file"
    fi
  done

  # Auto-detection if no IP found yet
  if [[ -z "$ip" ]]; then
    ip=$(ip route get 1.1.1.1 2>/dev/null | awk '/src/ {print $NF}')
  fi

  # More fallback detection for wifi mode
  if [[ -z "$ip" && -x "$(command -v ifconfig)" ]]; then
    ip=$(ifconfig wlan0 2>/dev/null | awk '/inet / {print $2}')
  fi

  if [[ -z "$ip" && "$mode" == "wifi" ]]; then
    ip=$(getprop dhcp.wlan0.ipaddress 2>/dev/null)
  fi

  if [[ -n "$ip" ]]; then
    echo "✅  Auto-detected IP: $ip" >&2
  fi

  # Manual entry if still no IP
  while [[ -z "$ip" ]]; do
    echo "❗️  Could not auto-detect a valid $mode IP." >&2
    if [[ "$mode" == "hotspot" ]]; then
      echo "💡  Common Android hotspot IPs include: 192.168.43.1, 192.168.4.1, 192.168.225.1" >&2
      echo "📝  If unsure, connect another device to your hotspot and check its gateway IP." >&2
    else
      echo "💡  To find it manually:" >&2
      echo "    1. Open Wi-Fi settings on your device." >&2
      echo "    2. Tap your connected Wi-Fi network." >&2
      echo "    3. Look for 'IP address' (e.g., 192.168.x.x)" >&2
    fi

    read -rp "👉  Enter IP manually (or 'Q' to quit): " ip_input >&2
    ip_input="${ip_input// /}"

    if [[ "$ip_input" =~ ^[Qq]$ ]]; then
      echo "❌  User cancelled manual IP entry." >&2
      return 1
    fi

    if [[ ! "$ip_input" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]]; then
      echo "❌  Invalid IP format. Must be like 192.168.x.x" >&2
      continue
    fi

    if ! ping -c 1 -W 1 "$ip_input" >/dev/null 2>&1; then
      echo "❗️  IP $ip_input is unreachable. Try again or enter 'q' to cancel." >&2
      continue
    fi

    ip="$ip_input"
  done

  # Update IP file: promote to top, remove duplicates, limit to 20 entries
  {
    echo "$ip"
    grep -Fxv "$ip" "$ip_file" 2>/dev/null
  } | head -n 20 > "$ip_file.tmp" && mv "$ip_file.tmp" "$ip_file"

  # Final IP to stdout only
  echo "$ip"
}

source_and_kill() {
  if [[ -f "$SERVER_INFO_FILE" ]]; then
    source_if_safe "$SERVER_INFO_FILE" || return 1
    [[ -n "$spid" ]] && kill_pid "$spid" "Server" || return
    [[ -n "$tpid" ]] && kill_pid "$tpid" "Tunnel" || return
    echo "🧹  Cleaning up server info file"
    rm "$SERVER_INFO_FILE"
  fi
}

start_cloudflared() {
  local args="$1"

  cloudflared tunnel $args --no-autoupdate > "$CLOUD_LOG_FILE" 2>&1 &
  tpid=$!
  echo "tpid=$tpid" >> "$SERVER_INFO_FILE"

  # Wait for the Cloudflare tunnel URL (max 15s)

  for i in {1..30}; do
    sleep 0.5
    URL=$(grep -o 'https://[^ ]*.trycloudflare.com' "$CLOUD_LOG_FILE" | head -n1)
    [[ -n "$URL" ]] && break
  done

  # Check for ERR/WRN lines in the log

  local all_warnings non_critical critical

  all_warnings=$(grep -Ei 'err|wrn' "$CLOUD_LOG_FILE" || true)
  non_critical='lookup cfd-features.argotunnel.com|ping_group_range|permission denied'
  critical=$(echo "$all_warnings" | grep -vE "$non_critical" || true)

  if [[ -n "$critical" ]]; then
    echo "🚨  Critical errors detected in Cloudflare log:"
    echo "$critical" | head -n 10
    return 1
  fi

  # Silent pass if only non-critical warnings
}

start_tunnel() {
  local port="$1"
  URL=""
  echo ""
  echo "🌐  Cloudflare Tunnel (Public Internet Access)"
  echo "🔓  This option exposes your shared files to the public internet."
  echo "⚠️   Ensure you are comfortable with the content you are sharing."
  echo "🔐  The connection is encrypted and served via Cloudflare's network."
  echo "🛡️   Your IP address is not directly exposed to clients."
  echo "⚠️   Tunnel works best with mobile data — some WiFi networks may block DNS or outbound tunnels."
  echo ""
  read -n1 -s -r -p $'\e[1m⏳  Initializing tunnel… Press Enter to continue, or any other key to quit: \e[0m' key
  echo ""
  [[ -n "$key" ]] && { echo "❌  Cancelled by user"; return 1; }

  echo "🌍  Connecting to Cloudflare Tunnel..."

  # First attempt: normal

  start_cloudflared "--url http://localhost:$port"

  # Retry with public DNS resolver if URL wasn't received

  if [[ -z "$URL" ]]; then
    echo "❌  Failed to retrieve Cloudflare tunnel URL"
    echo "🔁  Retrying with public DNS fallback..."

    if ! start_cloudflared "--url http://localhost:$port --resolver 1.1.1.1"; then
      echo "❌  Tunnel failed or is unstable. Exiting..."
      source_and_kill
      return 1
    fi
  fi

  # Final check: did we get the URL?
  if [[ -z "$URL" ]]; then
    echo "❌  Failed to retrieve Cloudflare tunnel URL after retries"
    echo "📝  Check $CLOUD_LOG_FILE for details"
    source_and_kill
    return 1
  fi

  WS_URL="${URL/https:/wss:}"
  echo "✅  Tunnel established successfully:"
}

check_and_clean() {
  local dir="${1:-$(pwd)}"
  local port spid tpid
  local server_running=false
  local tunnel_running=false

  is_exist -d "$dir" || return 1

  if [[ -f "$dir/$SERVER_INFO_FILE" ]]; then
    source_if_safe "$dir/$SERVER_INFO_FILE" || return 0  # loads spid, tpid, port

    [[ -n "$spid" && "$spid" =~ ^[0-9]+$ ]] && ps -p "$spid" > /dev/null 2>&1 && server_running=true
    [[ -n "$tpid" && "$tpid" =~ ^[0-9]+$ ]] && ps -p "$tpid" > /dev/null 2>&1 && tunnel_running=true

    if $server_running; then
      echo -e "\e[1m🚨  A server is already running (PID $spid)"
      echo -e "🤔  Do you want to kill it and launch new one? (y/N):\e[0m"
      read -rp "👉 " ans
      if [[ ! "${ans,,}" =~ ^y ]]; then
	echo "✋  Exiting without starting a new server."
	sleep 2
	return 1
      fi
      kill_pid "$spid" "Old Server" || return 0
    fi

    $tunnel_running && kill_pid "$tpid" "Old Tunnel" || return 0
  fi

  files_to_check=(
    "$dir/$SERVER_INFO_FILE"
    "$dir/$SERVER_LOG_FILE"
    "$dir/$CLOUD_LOG_FILE"
    "$dir/${dir##*/}.url"
    "$dir/${dir##*/}.png"
    "$dir/index.html"
    "$dir/favicon.ico"
  )

  for f in "${files_to_check[@]}"; do
    if [[ -e "$f" ]]; then
      echo "🧹  Cleaning leftovers from previous run..."
      rm -f "${files_to_check[@]}" 2>/dev/null
      break
    fi
  done

  return 0
}

review_index() {
  [[ "$SKIP_REVIEW" == "true" ]] && return 0

  if ! command -v w3m >/dev/null; then
    echo "❗️  w3m is required to review index.html but not available"
    return 0
  fi

  local index="$1"
  # Fallback to PWD/index.html if file does not exist
  [[ ! -f "$index" ]] && index="$PWD/index.html"

  # Warn if fallback file also doesn't exist
  if [[ ! -f "$index" ]]; then
    echo "❌  Index file not found !"
    return 1
  fi

  echo "🔍  Would you like to review the generated index page?"
  echo "📄  Press R to review or any other key to skip: "
  read -rp  "" choice
  [[ ! "${choice,,}" == "r" ]] && return 0

  echo "🔍  Opening index for review… (press 'q' then 'y' to exit)"
  sleep 1

  # Open with w3m silently
  w3m "$index" >/dev/null 2>&1
}

start_server() {
  local dynamic server_type server_exec server_dir port mode ip

  # Determine server type
  dynamic=false
  chat=false

  # Check first argument for type flags
  case "$1" in
    --dynamic)
      if [[ -x "$PYTHON_FILES_SCRIPT" ]]; then
	dynamic=true
        server_type="Dynamic"
	server_exec="$PYTHON_FILES_SCRIPT"
      fi
      shift ;;
    --dynamic-pdf)
      if [[ -x "$PYTHON_PDF_SCRIPT" ]]; then
	dynamic=true
        server_type="Dynamic PDF"
        server_exec="$PYTHON_PDF_SCRIPT"
      fi
      shift ;;
    --chat)
      if [[ -x "$PYTHON_CHAT_SCRIPT" ]]; then
        chat=true
        server_type="Chat"
        server_exec="$PYTHON_CHAT_SCRIPT"
      fi
      shift ;;
  esac

  # Determine server directory
  if [[ -z "$1" ]]; then
    server_dir="$PWD"
  elif [[ -d "$1" ]]; then
    server_dir="$1"
  elif [[ -f "$1" ]]; then
    server_dir="$(dirname "$1")"
  else
    echo "⚠️  '$1' is not a valid file or directory"
    echo "💡  Using current working directory instead"
    echo "📂  $PWD"
    server_dir="$PWD"
  fi

  # Determine port
  port=$(get_port "${2:-}") || return 1

  # Determine sharing mode
  mode=$(get_mode) || return 1

  case "$mode" in
    wifi|hotspot)
      ip=$(get_ip "$mode") || return 1
      URL="http://$ip:$port"
      WS_URL="ws://$ip:$port" ;;
    public)
      URL="" ;;
    *)
      echo "❌  Unknown mode: $mode"
      return 1 ;;
  esac

  # upload & password if dynamic
  local upload upload_status password_prompt password_status
  local index="$server_dir/index.html"

  curl_cmd=(curl --silent --fail "http://127.0.0.1:$port")

  if [[ "$dynamic" == true ]]; then
    curl_cmd=(curl --silent --head --fail "http://127.0.0.1:$port")  # default
    read -rp "📤  Type 'true' to enable the upload feature, or press Enter to disable: " upload
    upload="${upload,,}" # lower case convert
    upload="${upload//[[:space:]]/}"  # remove spaces

    if [[ "$upload" != "true" ]]; then
      upload="false"
      upload_status="🚫  Upload feature disabled."
      password_prompt="🔒  Enter a password to protect the server (or press Enter for none): "
    else
      upload_status="✅  Upload feature enabled."
      password_prompt="🔒  Enter a password to protect the server (required as upload is enabled): "
    fi

    while true ; do
      read -rp "$password_prompt" password
      if [[ -n "$password" ]]; then
	password_status="✅  Password protection enabled."
	curl_cmd=(curl --silent --head --fail --user "user:$password" "http://127.0.0.1:$port")
      elif [[ "$upload" == "true" && -z "$password" ]]; then
        echo "⚠️   Upload is enabled — password cannot be empty!"
        continue
      else
	password_status="🚫  Password protection disabled."
      fi
      break
    done

  elif [[ "$chat" == true ]]; then
    echo ""
  else
    server_type="Simple Dynamic"
    if [[ -f "$index" ]]; then
      review_index "$index"
      server_type="Static"
    fi
  fi

  # --- Unified launch dashboard ---
  echo ""
  echo "🚀  Launching $server_type Server from"
  echo "📂  $server_dir"
  echo "🔌  Port ($port)"
  [[ -n "$upload_status" ]] && echo "📤  $upload_status"
  [[ -n "$password_status" ]] && echo "🔒  $password_status"

  pause

  # --- Start the server ---
  if [[ "$dynamic" == true ]]; then
    setsid "$server_exec" "$port" "$server_dir" "$password" "$upload" > "$SERVER_LOG_FILE" 2>&1 &
  elif [[ "$chat" == true ]]; then
    setsid "$server_exec" "$port" "$server_dir" "QRMe" > "$SERVER_LOG_FILE" 2>&1 &
  else
    setsid busybox httpd -f -v -p "0.0.0.0:$port" -h "$server_dir" > "$SERVER_LOG_FILE" 2>&1 &
  fi

  spid=$!
  sleep 2

  # 1) Validate process exists after giving 2 seconds to attatch
  if ! ps -p "$spid" > /dev/null; then
    echo "❌  Server process failed to start"
    echo "📝  Check $SERVER_LOG_FILE"
    sleep 5
  fi

  # 2) Health check: up to 5 silent retries
  success=false
  for i in {1..5}; do
    if "${curl_cmd[@]}" -o /dev/null; then
      success=true
      break
    fi
    sleep 1
  done

  if ! $success; then
    echo "❌  Server did not respond after 5 attempts. Killing process $spid..."
    kill_pid "$spid" "Server" || return 1
    return 1
  fi

  echo "port=$port" > "$SERVER_INFO_FILE"
  echo "spid=$spid" >> "$SERVER_INFO_FILE"

  # Start tunnel if server is live and mode is public
  if [[ "$mode" == "public" ]]; then
    start_tunnel "$port" || return 1
  fi

  touch favicon.ico # Empty for now

  # At this stage we should have URL
  # URL=http://$ip:$port or URL=tunnel URL

  if [[ -n "$URL" ]]; then
    URL="${URL%/}" # remove any trailing slash
    [[ -f "$1" ]] && URL="$URL/$(basename "$1")" # file mode
  else
    echo "❌  Failed to establish server URL"
    source_and_kill && return 1 || return 1
  fi

  if ! generate_qr "$URL"; then
    echo "⚠️   Server is running but QR generation failed."
    echo "📎  Access server by opening this URL in your browser:"
    echo "    $URL"

    echo "📟  Trying ANSI QR display..."
    if ! echo "$URL" | qrencode -t ANSIUTF8 2>/dev/null; then
      echo "❌  ANSI QR display failed too."
    fi
  fi

  echo ""
  echo "🔔  Pressing Ctrl+C or closing the terminal will NOT stop the server"
  echo "🛑  Use the main menu to manage or stop running servers."
}

#################################

download_icon() {
  local icon="$1"

  declare -A ICON_URLS=(
    [wifi]="https://cdn-icons-png.flaticon.com/512/747/747982.png"
    [website]="https://cdn-icons-png.flaticon.com/512/616/616450.png"

    [clipboard]="https://cdn-icons-png.flaticon.com/512/1159/1159633.png"
    [contact]="https://cdn-icons-png.flaticon.com/512/3135/3135715.png"
    #[contact]="https://cdn-icons-png.flaticon.com/512/1144/1144709.png"
    [calendar]="https://cdn-icons-png.flaticon.com/512/3413/3413253.png"

    [call]="https://cdn-icons-png.flaticon.com/512/724/724664.png"
    [sms]="https://cdn-icons-png.flaticon.com/512/726/726623.png"
    [whatsapp]="https://cdn-icons-png.flaticon.com/512/733/733585.png"
    [email]="https://cdn-icons-png.flaticon.com/512/10747/10747208.png"
    [location]="https://cdn-icons-png.flaticon.com/512/684/684908.png"
    [facebook]="https://cdn-icons-png.flaticon.com/512/124/124010.png"
    [instagram]="https://cdn-icons-png.flaticon.com/512/174/174855.png"
    [x]="https://cdn-icons-png.flaticon.com/512/5968/5968849.png"
    [telegram]="https://cdn-icons-png.flaticon.com/512/2111/2111646.png"
    [linkedin]="https://cdn-icons-png.flaticon.com/512/174/174857.png"
    [github]="https://cdn-icons-png.flaticon.com/512/733/733553.png"
    [tiktok]="https://cdn-icons-png.flaticon.com/512/3046/3046122.png"
    [youtube]="https://cdn-icons-png.flaticon.com/512/1384/1384060.png"

    [pdf]="https://cdn-icons-png.flaticon.com/512/337/337946.png"
    [file]="https://cdn-icons-png.flaticon.com/512/716/716784.png"
  )


  if [[ -z "${ICON_URLS[$icon]}" ]]; then
    echo "❌  Unknown icon: $icon"
    return 1
  fi

  (
    enter_or_create "$ICONS_DIR"
    local icon_file="${icon}.png"
    if [[ ! -f "$icon_file" ]]; then
      echo "⬇️   Downloading icon for $icon..."
      if ! curl -s -L -o "$icon_file" "${ICON_URLS[$icon]}"; then
        echo "❌  Failed to download icon for $icon"
      fi
    fi
  )
}

share_file() {
  local -a files=("$@")
  local existing_files=()

  for f in "${files[@]}"; do
    if [[ -f "$f" ]]; then
      existing_files+=("$f")
    else
      echo "⚠️  File not found: $f"
    fi
  done

  if [[ ${#existing_files[@]} -eq 0 ]]; then
    echo "⚠️  No files found"
    return 1
  fi

  if command -v bluetooth-sendto >/dev/null 2>&1; then
    for f in "${existing_files[@]}"; do
      bluetooth-sendto "$f"
    done
  elif command -v termux-share >/dev/null 2>&1; then
    termux-share "${existing_files[@]}"
  else
    echo "⚠️  No compatible sharing method found."
    return 1
  fi
}

share_qr() {
  local payload="$1"     # Can be URL or raw content
  local img_file="$2"    # QR image file path
  local url_file="$3"    # URL file path .. Optional, only if payload is URL

  while true; do
    echo ""
    echo "📤  Share & Action Options:"
    local idx=1
    unset map
    declare -A map

    if [[ -n "$url_file" ]]; then
      map[$idx]="copy_url"; echo "$idx)  📋  Copy URL to clipboard"; ((idx++))
      map[$idx]="open_url"; echo "$idx)  🌐  Open URL in browser"; ((idx++))
      map[$idx]="preview_url"; echo "$idx)  🔎  Preview URL in w3m"; ((idx++))
    fi

    map[$idx]="open_qr"; echo "$idx)  🔳  Open QR image"; ((idx++))
    map[$idx]="share_qr"; echo "$idx)  📤  Share QR image"; ((idx++))

    if [[ -n "$url_file" ]]; then
      map[$idx]="share_url"; echo "$idx)  🔗  Share URL file"; ((idx++))
      map[$idx]="share_both"; echo "$idx)  📦  Share both QR + URL"; ((idx++))
    fi

    echo ""
    echo "Q)  ❌  Quit and return"

    read -rp "👉  Choose option: " choice
    if [[ "${choice,,}" == "q" ]]; then
      echo "🚪  Exiting Share Menu..."
      return
    fi


    [[ -z "${map[$choice]+x}" ]] && invalid && continue

    action="${map[$choice]}"
    [[ -z "$action" ]] && invalid && continue

    case "$action" in
      copy_url)
	if command -v termux-clipboard-set >/dev/null 2>&1; then
	  echo "$payload" | termux-clipboard-set
	  echo "✅  Copied to Android clipboard."
	elif command -v xclip >/dev/null 2>&1; then
	  echo "$payload" | xclip -selection clipboard
	  echo "✅  Copied to Linux clipboard."
	elif command -v pbcopy >/dev/null 2>&1; then
	  echo "$payload" | pbcopy
	  echo "✅  Copied to macOS clipboard."
	else
	  echo "⚠️  No clipboard utility found."
	fi ;;

      open_url)
 	if command -v xdg-open >/dev/null 2>&1; then
	  xdg-open "$payload" &
	elif command -v termux-open-url >/dev/null 2>&1; then
	  termux-open-url "$payload"
	else
	  echo "⚠️  No browser found."
	fi
        ;;

      preview_url)
	if command -v w3m >/dev/null 2>&1; then
	  echo "🌐  Opening in w3m... Press 'q' to exit."
	  w3m "$payload"
	else
	  echo "⚠️  w3m not installed."
	fi ;;

      open_qr)
	if command -v termux-open >/dev/null 2>&1; then
	  termux-open "$img_file"
	elif command -v xdg-open >/dev/null 2>&1; then
	  xdg-open "$img_file"
	else
	  echo "⚠️  No image viewer available."
	fi ;;

      share_qr)
	share_file "$img_file" ;;

      share_url|share_both)
	share_file "$url_file"
	[[ "$action" == "share_both" ]] && share_file "$img_file" ;;
    esac
  done
}

display_qr() {
  local payload="$1"
  local img_file="${2:-$(basename "$(pwd)").png}"
  local url_file # Optional

  echo ""
  echo "========================================"
  echo "🎨  QR image: $img_file"

  if [[ "$payload" =~ ^https?:// ]]; then
    url_file="${img_file%.png}.url"
    echo "$payload" > "$url_file"
    echo "🌐  URL:"
    echo "$payload"
  else
    echo "📦  Payload Preview:"
    echo "$payload" | head -n 15
    [[ $(echo "$payload" | wc -l) -gt 15 ]] && echo "… (truncated)"
  fi

  echo "📟  Console QR preview:"
  echo ""
  echo "$payload" | qrencode -t ANSIUTF8
  echo "========================================"
  echo ""

  share_qr "$payload" "$img_file" "$url_file"
}

generate_qr() {
  local payload="$1"
  local icon="${2:-}"
  local img_file="${3:-$(basename "$(pwd)").png}"
  local display="${4:-true}"
  local overlay="${5:-true}"

  if [[ -z "$payload" ]]; then
    echo "❌  No Payload provided for QR code."
    return 1
  fi

  echo "🎨  Generating QR code..."
  if ! echo "$payload" | qrencode -o base_qr.png -s 10 -l H; then
    echo "❌  Failed to generate QR code."
    return 1
  fi

  local moved=0

  if [[ "$overlay" = "true" ]]; then
    if command -v magick >/dev/null 2>&1; then
      local logo_file="$ICONS_DIR/QRMe.png"
      local icon_file
      if [[ -n "$icon" ]]; then
        download_icon "$icon" && icon_file="${ICONS_DIR}/${icon}.png"
        if [[ -f "$icon_file" ]]; then
          logo_file="$icon_file"
          echo "🔄  Using icon-specific logo"
        else
          echo "📘  Specific icon not found, using default logo"
        fi
      fi

      if [[ -f "$logo_file" ]]; then
        echo "🧩  Overlaying logo: $logo_file"
        local qr_size logo_size
        qr_size=$(identify -format "%w" base_qr.png)
        logo_size=$(( qr_size / 5 ))

        magick "$logo_file" -resize "${logo_size}x${logo_size}" logo_resized.png
        magick logo_resized.png -background white -gravity center \
          -extent "$((logo_size + 20))x$((logo_size + 20))" logo_padded.png
        magick base_qr.png logo_padded.png -gravity center -compose over \
          -composite "$img_file"
        moved=1
        rm -f logo_resized.png logo_padded.png base_qr.png
      else
        echo "⚠️  No logo found — skipping logo overlay"
      fi
    else
      echo "⚠️  'magick' not found — skipping logo overlay"
    fi
  else
    echo "⚠️  Logo overlay was not requested"
  fi

  # If no overlay was done, move base QR
  (( ! moved )) && mv base_qr.png "$img_file" && moved=1

  echo "✅  QR code generated successfully"

  if [[ "$display" = "true" ]]; then
    if ! display_qr "$payload" "$img_file"; then
      echo "❌  Failed to display QR — access it here:"
      echo "📂  $PWD/$img_file"
    fi
  else
    echo "💡  Display was not requested — access your QR here:"
    echo "📂  $PWD/$img_file"
  fi
}

build_qr() {
  # Helper that use subshell to generate qr in desired folder
  local folder="$1"
  local payload="$2"
  local icon="$3" # Optional overlay icon
  local img_file="$4" # Optional customize image file name
  (
    enter_or_create "$folder" || return 1
    generate_qr "$payload" "$icon" "$img_file" || return 1
  ) || return 1
}

#################################

# Unicode icon map
declare -A icon_map=(
  ["wifi"]="📶"
  ["website"]="🌐"
  ["location"]="📍"
  ["phone"]="📞 💬"
  ["email"]="📧"
  ["clipboard"]="📋"
  ["contacts"]="🧑‍"
  ["contact"]="🧑‍"
  ["vcard"]="🪪"
  ["calendar"]="📅"
  ["social"]="👥"
  ["pdf"]="📚"
  ["files"]="📂"
)

declare -A friendly_name_map=(
  [website]="Website"
  [location]="Location"
  [phone]="Number"
  [social]="Profile"
  [contact]="Contact"
  [vcard]="Business Card"
  [calendar]="Event"

)

is_exist() {
  local flag="$1"
  shift

  case "$flag" in
    -d)  # directory
      for path in "$@"; do
        [[ -d "$path" ]] || {
          ui_msgbox "❌  Directory '$path' does not exist."
          return 1
        }
      done
      ;;
    -f)  # file
      for path in "$@"; do
        [[ -f "$path" ]] || {
          ui_msgbox "❌  File '$path' does not exist."
          return 1
        }
      done
      ;;
    -e)  # generic path
      for path in "$@"; do
        [[ -e "$path" ]] || {
          ui_msgbox "❌ Path '$path' does not exist."
          return 1
        }
      done
      ;;
    -n)  # empty string
      for str in "$@"; do
        [[ -n "$str" ]] || {
          ui_msgbox "❌  String 'str' is empty: '$str'"
          return 1
        }
      done
      ;;
    *)
      ui_msgbox "⚠️ Invalid flag '$flag'. Use -d, -f, -e, or -n."
      return 2
      ;;
  esac
  return 0
}

launch_tool() {
  local tool dir_var dir options_var actions_var options actions title
  tool="$1"

  [[ -z "$tool" ]] && {
    ui_msgbox "❌  No tool specified."
    return 1
  }

  # Check if dir variable exists and is non-empty
  dir_var="${tool^^}_DIR"   # e.g., CONTACT_DIR from "contact"
  dir="${!dir_var}"

  if [[ -z "$dir" ]]; then
    ui_msgbox "❌  Unknown tool: $tool"
    return 1
  fi

  # Check if options and actions arrays exist
  options_var="${tool}_options[@]"
  actions_var="${tool}_actions[@]"

  if ! declare -p "${tool}_options" &>/dev/null || \
     ! declare -p "${tool}_actions" &>/dev/null; then
    ui_msgbox "❌  Missing options/actions for tool: $tool"
    return 1
  fi

  options=("${!options_var}")
  actions=("${!actions_var}")

  # Validate matching lengths
  if [[ ${#options[@]} -ne ${#actions[@]} ]]; then
    ui_msgbox "❌  Options and actions mismatch for tool: $tool"
    return 1
  fi

  # Tool icon for dialog title (optional)
  title="${icon_map[$tool]:-🔧}  ${tool^} QR Tool"


  local count=0

  while true; do
    [[ count -gt 0 ]] && pause # Pause only with return
    count=$((count + 1))

    enter_or_create "$dir"

    local menu_items=()
    for i in "${!options[@]}"; do
      menu_items+=("$((i + 1))" "${options[$i]}")
    done

    local option index
    option=$(ui_menu "$title" "🔘  Select Option:" "${menu_items[@]}")

    index=$((option - 1))
    if [[ "$index" -ge 0 && "$index" -lt ${#actions[@]} ]]; then
      "${actions[$index]}"
    else
      echo "🚪  Exiting ${tool} Tool..." && break
    fi
  done
}

list_items() {
  local mode="$1"          # subdirs or subfiles
  local pattern="$2"       # for --files: the pattern to match
  local message="${3:-⚠️  Nothing exists here!}"

  local -n result_array="$mode"   # Pass in "subdirs" or "subfiles"
  subdirs=()
  subfiles=()
  result_array=()

  if [[ "$mode" == "subdirs" ]]; then
    mapfile -t result_array < <(find . -mindepth 1 -maxdepth 1 -type d | sed 's|^\./||' | sort)
  elif [[ "$mode" == "subfiles" ]]; then
    pattern="${pattern:-*}"  # default to all files
    mapfile -t result_array < <(find . -maxdepth 1 -type f -name "$pattern" | sed 's|^\./||' | sort)
  fi

  if [[ ${#result_array[@]} -eq 0 ]]; then
    ui_msgbox "$message"
    return 1
  fi

  menu=()
  for item in "${result_array[@]}"; do
    menu+=("$item" "")
  done
}

select_item_from_list() {
  local dir_path="$1"
  local mode="$2" # subdirs or subfiles
  local menu_title="$3"
  local item_prompt="$4"
  local pattern="$5" # optional with subfiles
  local item

  enter_or_create "$dir_path"
  ! list_items "$mode" "$pattern" && return 1 # If the list is empty

  item=$(ui_menu "$menu_title" "$item_prompt" "${menu[@]}")

  echo "$item" # Return the selected item
}

sanitize() {
  local input name

  # Converting all letters to lowercase
  # Replacing non-alphanumeric characters with underscores (_)
  # Collapsing multiple underscores into a single one
  # Removing leading and trailing underscores

  input="$1"
  name=$(echo "$input" | tr '[:upper:]' '[:lower:]' | tr -cs 'a-z0-9' '_' | tr -s '_')
  name=${name#_}
  name=${name%_}
  echo "$name"
}

trim() {
  local var="$*"
  # Strip ANSI escape sequences (optional, for GUI pastes or terminal artifacts)
  var=$(echo "$var" | sed $'s/\x1b\[[0-9;]*[a-zA-Z]//g')
  var="${var#"${var%%[![:space:]]*}"}"  # Trim leading
  var="${var%"${var##*[![:space:]]}"}"  # Trim trailing
  echo -n "$var"
}

urlencode() {
  # Percent-encode a string; preserves unreserved chars and '/' (matches Python urllib.parse.quote defaults).
  local LC_ALL=C s="$1" out="" i c
  for ((i=0; i<${#s}; i++)); do
    c="${s:i:1}"
    case "$c" in
      [a-zA-Z0-9._~/-]) out+="$c" ;;
      *) printf -v c '%%%02X' "'$c"; out+="$c" ;;
    esac
  done
  printf '%s' "$out"
}

# ── UI helpers (pure bash replacements for dialog) ─────────────────────────
# Convention: prompts/UI go to stderr; the result (if any) goes to stdout.
# Callers can use `val=$(ui_menu ...)` exactly like `val=$(dialog ... 3>&1 1>&2 2>&3)`.

ui_msgbox() {
  # ui_msgbox "message" [title]
  local msg="$1" title="${2:-}"
  echo >&2
  [[ -n "$title" ]] && printf '\e[1;36m── %s ──\e[0m\n' "$title" >&2
  printf '%b\n' "$msg" >&2
  printf '\e[2mPress Enter to continue…\e[0m ' >&2
  read -r _ </dev/tty 2>/dev/null || read -r _
  echo >&2
}

ui_yesno() {
  # ui_yesno "question" [default:Y|N]   returns 0 for yes, 1 for no
  local q="$1" def="${2:-Y}" reply hint='[Y/n]'
  [[ "$def" =~ ^[Nn]$ ]] && hint='[y/N]'
  printf '\e[1;33m%b\e[0m %s ' "$q" "$hint" >&2
  read -r reply </dev/tty 2>/dev/null || read -r reply
  reply="${reply:-$def}"
  [[ "$reply" =~ ^[Yy] ]]
}

ui_inputbox() {
  # ui_inputbox "prompt" [default]    echoes entered value
  local prompt="$1" default="${2:-}" reply
  if [[ -n "$default" ]]; then
    printf '\e[1;36m%s\e[0m [\e[2m%s\e[0m]: ' "$prompt" "$default" >&2
  else
    printf '\e[1;36m%s\e[0m: ' "$prompt" >&2
  fi
  read -r reply </dev/tty 2>/dev/null || read -r reply
  printf '%s' "${reply:-$default}"
}

ui_editbox() {
  # ui_editbox <file>   opens $EDITOR on file
  local file="$1" ed="${EDITOR:-}" cand
  if [[ -z "$ed" ]]; then
    for cand in nano vi vim; do
      command -v "$cand" >/dev/null 2>&1 && { ed="$cand"; break; }
    done
  fi
  [[ -z "$ed" ]] && { echo "❌  No editor available (set \$EDITOR)" >&2; return 1; }
  "$ed" "$file" </dev/tty >/dev/tty 2>&1
}

ui_menu() {
  # ui_menu "title" "prompt" TAG1 LABEL1 TAG2 LABEL2 ...
  # Echoes selected TAG on stdout; returns 1 on cancel/invalid.
  local title="$1" prompt="$2"; shift 2
  local tags=() labels=()
  while [[ $# -gt 0 ]]; do
    tags+=("$1"); labels+=("${2:-}"); shift 2
  done
  local n=${#tags[@]}
  [[ $n -eq 0 ]] && return 1
  echo >&2
  printf '\e[1;36m── %s ──\e[0m\n' "$title" >&2
  [[ -n "$prompt" ]] && printf '%b\n\n' "$prompt" >&2
  local i
  for ((i=0; i<n; i++)); do
    if [[ "${tags[i]}" == "$((i+1))" ]]; then
      # Numeric sequential tag — don't repeat it; show the label directly.
      printf '  \e[1;33m%2d)\e[0m %s\n' "$((i+1))" "${labels[i]:-${tags[i]}}" >&2
    elif [[ -n "${labels[i]}" ]]; then
      printf '  \e[1;33m%2d)\e[0m %s  \e[2m— %s\e[0m\n' "$((i+1))" "${tags[i]}" "${labels[i]}" >&2
    else
      printf '  \e[1;33m%2d)\e[0m %s\n' "$((i+1))" "${tags[i]}" >&2
    fi
  done
  echo >&2
  printf '  \e[1;31m 0)\e[0m ❌  Cancel / Back\n\n' >&2
  local pick
  while :; do
    printf '➤ Select [1-%d, 0 to cancel]: ' "$n" >&2
    read -r pick </dev/tty 2>/dev/null || read -r pick || return 1
    [[ -z "$pick" || "$pick" == 0 || "${pick,,}" == q ]] && return 1
    if [[ "$pick" =~ ^[0-9]+$ ]] && (( pick >= 1 && pick <= n )); then
      printf '%s' "${tags[$((pick-1))]}"
      return 0
    fi
    printf '\e[31m  Invalid selection.\e[0m\n' >&2
  done
}

ui_fselect() {
  # ui_fselect "title" [start_dir]   echoes chosen absolute file path
  local title="$1" start="${2:-$PWD}"
  local cur item
  cur="$(cd "$start" 2>/dev/null && pwd)" || { echo "❌  bad path: $start" >&2; return 1; }
  while :; do
    local dirs=() files=()
    while IFS= read -r -d '' item; do
      dirs+=("${item#./}")
    done < <(cd "$cur" && find . -mindepth 1 -maxdepth 1 -type d -printf '%P\0' 2>/dev/null | sort -z)
    while IFS= read -r -d '' item; do
      files+=("${item#./}")
    done < <(cd "$cur" && find . -mindepth 1 -maxdepth 1 -type f -printf '%P\0' 2>/dev/null | sort -z)

    local pairs=()
    [[ "$cur" != "/" ]] && pairs+=(".." "⬆️  parent")
    for item in "${dirs[@]}";  do pairs+=("$item/" "📁 directory"); done
    for item in "${files[@]}"; do pairs+=("$item"  "📄 file");      done

    local pick
    pick=$(ui_menu "$title" "📂  $cur" "${pairs[@]}") || return 1
    if [[ "$pick" == ".." ]]; then
      cur="$(dirname "$cur")"
    elif [[ "${pick: -1}" == "/" ]]; then
      cur="$cur/${pick%/}"
    else
      printf '%s' "$cur/$pick"
      return 0
    fi
  done
}

get_input() {
  local tool="$1"
  local prompt="$2"
  local default="$3"
  local required="${4:-false}"  # true or false
  local multiline="${5:-false}"  # Support for multi line input

  local icon="${icon_map[${tool,,}]}" # Case insensitive
  local tmpfile rc

  while true; do
    unset INPUT # Start clean

    if [[ "$multiline" == true ]]; then
      tmpfile=$(mktemp)
      echo "$default" > "$tmpfile"
      ui_msgbox "📝  Edit multi-line input in your editor, save and exit." "$icon $tool QR tool"
      ui_editbox "$tmpfile" || { rm -f "$tmpfile"; return 1; }
      INPUT=$(<"$tmpfile")
      rm -f "$tmpfile"
      INPUT=$(echo "$INPUT" | tr -d '\r')

    else
      INPUT=$(ui_inputbox "$prompt" "$default")
      [[ -z "$INPUT" && -z "$default" ]] && return 1  # treat empty as cancel

    fi
    INPUT=$(trim "$INPUT")

    if [[ "$required" == true && -z "$INPUT" ]]; then
      ui_msgbox "⚠️  This field is required."
      default="$INPUT" # Retain user attempt
      continue
    fi
    return 0
  done
}

get_unique_name() {
  local tool="$1"
  local oldname="$2" # Optional: name being edited
  local friendly prompt name emoji type choice

  friendly="${friendly_name_map[${tool,,}]:-$tool}"
  prompt="📝 Enter a name for this $friendly\n(used as file/folder name):"

  while true; do
    get_input "$tool" "$prompt" "$oldname" "true" || return 1
    case "$tool" in
      PDF)
        name="$INPUT" ;; # keep dots and extension
      *)
        name=$(sanitize "$INPUT") ;; # safe for folder names
    esac

    if [[ -z "$name" ]]; then
      ui_msgbox "⚠️  Name cannot be empty."
      continue
    fi

    if [[ "$name" != "$oldname" && -e "$name" ]]; then

      type="folder" ; emoji="📁"
      [[ -f "$name" ]] && { type="file"; emoji="📄"; }

      choice=$(ui_menu "$name already exists" \
        "⚠️  A $type named '$name' already exists.\nWhat would you like to do?" \
        "Rename"     "📝  Choose a different name" \
        "Overwrite"  "$emoji  Overwrite existing $type")

      [[ -z "$choice" ]] && return 1
      case "$choice" in
        Rename)
          continue # Repeat
	  ;;
        Overwrite)
          ui_yesno "Are you sure you want to delete and overwrite '$name'?" >/dev/tty
          [[ $? -ne 0 ]] && continue
          rm -rf -- "$name" # Works for both files or folders
          ui_msgbox "🚮  Existing $type removed. Continuing." >/dev/tty
	  ;;
      esac
    fi
    echo "$name"
    return 0
  done
}

rename_selected() {
  local tool="$1"
  local oldname="$2" # existing file or folder name
  local newname file filename renamed

  is_exist -e "$oldname" || return 1

  newname=$(get_unique_name "$tool" "$oldname") || return 1

  # Rename the main file/folder
  mv -- "$oldname" "$newname"

  # If it's a folder, rename related files inside it
  if [[ -d "$newname" ]]; then
    shopt -s nullglob
    for file in "$newname"/*; do
      filename=$(basename "$file")
      renamed="${filename//$oldname/$newname}"
      if [[ "$filename" != "$renamed" ]]; then
        mv -- "$newname/$filename" "$newname/$renamed"
      fi
    done
    shopt -u nullglob
  fi

  ui_msgbox "✅  Renamed '$oldname' to '$newname' successfully."
}

view_selected() {
  local profile="$1"
  local url_file img_file payload

  is_exist -d "$profile" || return 1

  (
    enter_or_create "$profile" || return 1

    url_file="${profile}.url"
    img_file="${profile}.png"
    payload=$(<"$url_file")

    if [[ ! -f "$url_file" && ! -f "$img_file" ]]; then
      # Case 1: Neither URL nor image
      ui_msgbox "❌  No QR data or image found for '$profile'."
      return 1

    elif [[ -f "$url_file" && -f "$img_file" ]]; then
      # Case 2: Both URL and image exist
      display_qr "$payload" "$img_file"

    elif [[ -f "$url_file" && ! -f "$img_file" ]]; then
      # Case 3: URL exists but image missing >> Regenerate img then display
      qrencode -o "$img_file" "$payload" || {
        ui_msgbox "❌  Failed to generate QR image."
        return 1
      }
      display_qr "$payload" "$img_file"

    elif [[ ! -f "$url_file" && -f "$img_file" ]]; then
      # Case 4: Only image exists
      ui_msgbox "⚠️  QR data file missing, opening existing image."
      if command -v termux-open >/dev/null 2>&1; then
        termux-open "$img_file"
      elif command -v xdg-open >/dev/null 2>&1; then
        xdg-open "$img_file"
      else
        ui_msgbox "⚠️  No image viewer available."
      fi
    fi
  ) || return 1
}

delete_selected() {
  local profile="$1"

  is_exist -e "$profile" || return 1

  ui_yesno "❓  Are you sure you want to delete '$profile'?" || return 1
  rm -rf -- "$profile" # Both file or folder
  ui_msgbox "🚮  Deleted '$profile'"
  return 0
}

#################################

add_new_wifi() {
  local ssid type pass escaped_ssid escaped_pass wifi_data name

  get_input "Wifi" "📶 Enter Wi-Fi SSID:" "" true || return
  ssid="$INPUT"

  type=$(ui_menu "🔐 Security Type" "Select security type:" \
    WPA "WPA/WPA2 Personal" \
    WEP "WEP" \
    nopass "Open (No password)") || return

  if [[ "$type" != nopass ]]; then
    get_input "Wifi" "🔐 Enter Wi-Fi Password:" "" true || return
    pass="$INPUT"
  fi

  # Escape for QR
  escaped_ssid="${ssid//\\/\\\\}"; escaped_ssid="${escaped_ssid//;/\\;}"
  escaped_pass="${pass//\\/\\\\}"; escaped_pass="${escaped_pass//;/\\;}"

  wifi_data="WIFI:S:${escaped_ssid};T:${type};P:${escaped_pass};;"

  [[ "$type" == nopass ]] && wifi_data="WIFI:S:${escaped_ssid};T:nopass;;"

  name=$(get_unique_name "Wifi") || return 1
  build_qr "$name" "$wifi_data" "wifi" || return 1
}

manage_wifi_list() {
  local profile action

  while true; do
    profile=$(select_item_from_list "$WIFI_DIR" "subdirs" "📶 🧰  WiFi Profiles Management" "🔘  Select a WiFi Profile to manage:") || return 1
    [[ -z "$profile" ]] && return

    while true; do
      action=$(ui_menu "📡  $profile" "🔘  Choose action:" \
        1 "🔎  View Profile QR" \
        2 "📝  Rename This Profile" \
        3 "🚮  Delete This Profile")

      [[ -z "$action" ]] && break # Back to profiles list
      case "$action" in
        1)  view_selected "$profile" ;;
        2)  rename_selected "wifi" "$profile" && break ;;
        3)  delete_selected "$profile" && break ;;
      esac
    done
  done
}

wifi_options=(
  [1]="➕  Add New Wi-Fi Network"
  [2]="🧰  Manage Wi-Fi Networks List"
)

wifi_actions=(
  [1]=add_new_wifi
  [2]=manage_wifi_list
)

#################################

validate_website() {
  local url="$1"
  local mode="${2:-basic}"  # default to basic

  [[ -z "$url" ]] && return 1

  # Ensure scheme
  if ! [[ "$url" =~ ^https?:// ]]; then
    url="https://$url"
  fi

  # Ensure something after http(s)://
  ! [[ "$url" =~ ^https?://.+ ]] && return 1

  if [[ "$mode" != strict ]]; then
    echo "$url"
    return 0
  fi

  # Strict mode: check reachability via curl
  local http_code curl_status
  echo "🔎  Checking URL reachability..." >&2
  echo "🌐  Internet connection required" >&2

  for i in {1..5}; do
    http_code=$(curl -A "Mozilla/5.0" -s -o /dev/null -w "%{http_code}" --max-time 5 -L "$url")
    curl_status=$?

    if [ "$curl_status" -eq 0 ] && [[ $http_code =~ ^(2|3)[0-9]{2}$ ]]; then
      echo "✅  URL is reachable (HTTP Status: $http_code)." >&2
      echo "$url"
      return 0
    else
      echo "⏳  Retry $i: 📡 HTTP Code: $http_code | 🚪 Curl Exit: $curl_status" >&2
      sleep 1
    fi
  done

  echo "❌  Final check failed. 📡 HTTP Code: $http_code | 🚪 Curl Exit: $curl_status" >&2
  return 1
}

add_new_website() {
  local web name default

  # URL Input and Validation Loop
  while true; do
    get_input " Website" "🌐 Enter website URL (e.g., https://example.com):" "$default" "true" || return 1
    if web="$(validate_website "$INPUT" "strict")"; then
      break
    fi
    ui_yesno "❌  Invalid URL format.\nDo you want to retry?" || return 1
    default="$INPUT" # Retain user attempt for next trial
  done

  # Name Input and Validation
  name=$(get_unique_name "Website") || return 1
  build_qr "$name" "$web" "website" || return 1
}

manage_websites_list() {
  local web action

  while true; do
    web=$(select_item_from_list "$WEBSITES_DIR" "subdirs" "🌐 🧰  Websites List Management" "🔘  Select a website to manage:") || return 1
    [[ -z "$web" ]] && return

    while true; do
      action=$(ui_menu "🌐  $web" "🔘 Choose action:" \
        1 "🔎  View QR Code" \
        2 "📝  Rename Website" \
        3 "🚮  Delete Website")

      [[ -z "$action" ]] && break
      case "$action" in
        1)  view_selected "$web" ;;
        2)  rename_selected "website" "$web" && break ;;
        3)  delete_selected "$web" && break ;;
      esac
    done
  done
}

website_options=(
  [1]="➕  Add New Website"
  [2]="🧰  Manage Websites List"
)

website_actions=(
  [1]=add_new_website
  [2]=manage_websites_list
)

#################################

validate_location() {
  local loc="$1"

  [[ -z "$loc" ]] && return 1  # empty input

  # Accept standard Google Maps links
  [[ $loc =~ ^https?://(www\.)?google\.[a-z.]+/maps ]] && return 0

  # Accept shortened Google Maps links (e.g., from mobile apps)
  [[ $loc =~ ^https?://maps\.app\.goo\.gl/ ]] && return 0

  return 1
}

add_new_location() {
  local loc name default

  while true; do
    get_input " Location" "📍 Enter Google Maps link (starts with https://www.google.com/maps...):" "$default" "true" || return 1
    loc="$INPUT"

    validate_location "$loc" && break
    ui_yesno "❌  Invalid Google Maps URL.\nDo you want to retry?" || return 1
    default="$INPUT"
  done

  name=$(get_unique_name "Location") || return 1
  build_qr "$name" "$loc" "location" || return 1
}

manage_locations_list() {
  local loc action

  while true; do
    loc=$(select_item_from_list "$LOCATIONS_DIR" "subdirs" "📍 🧰  Locations List Management" "🔘  Select a location to manage:") || return 1
    [[ -z "$loc" ]] && return

    while true; do
      action=$(ui_menu "📍  $loc" "🔘 Choose action:" \
        1 "🔎  View QR Code" \
        2 "📝  Rename Location" \
        3 "🚮  Delete Location")

      [[ -z "$action" ]] && break
      case "$action" in
        1)  view_selected "$loc" ;;
        2)  rename_selected "location" "$loc" && break ;;
        3)  delete_selected "$loc" && break ;;
      esac
    done
  done
}

location_options=(
  [1]="➕  Add New Location"
  [2]="🧰  Manage Locations List"
)

location_actions=(
  [1]=add_new_location
  [2]=manage_locations_list
)

#################################

add_new_text() {
  local max_chars=3000  # reasonable safe limit for QR text
  local text default length ts filename

  while true; do
    get_input "clipboard" "📋  Enter Text \n✏️  Paste or type any text to generate QR:\n(Max ${MAX_CHARS} characters)" "$default" "true" "true" || return 1
    text="$INPUT"

    length=${#text}
    (( length <= max_chars )) && break
    ui_msgbox "❌  Text too long (${length} characters).\nMaximum allowed is ${max_chars} characters."
    default="$INPUT"
  done

  if ui_yesno "❓  Save this text for later use?"; then
    ts=$(date +"%Y%m%d_%H%M%S")
    filename="clipboard_${ts}"
    echo "$text" > "${filename}.txt"
  fi
  generate_qr "$text" "clipboard" || return 1
}

manage_clipboard_list() {
  local clip action text

  while true; do
    clip=$(select_item_from_list "$CLIPBOARD_DIR" "subfiles" "📄 🧰  Clipboards Management" "🔘  Select a text to manage:" ".txt") || return 1
    [[ -z "$clip" ]] && return

    text=$(cat "$clip")
    action=$(ui_menu "🗂  $clip" "Choose action:" \
      1 "📄  View Text" \
      2 "🔎  View Text QR" \
      3 "🚮  Delete Text")

    [[ -z "$action" ]] && break
    case "$action" in
      1)  ui_msgbox "$text" "📋 $clip" ;;
      2)  generate_qr "$text" "clipboard" ;;
      3)  delete_selected "$clip" ;;
    esac
  done
}

clipboard_options=(
  [1]="➕  Add New Text"
  [2]="🧰  Manage Clipboard List"
)

clipboard_actions=(
  [1]=add_new_text
  [2]=manage_clipboard_list
)

#################################

validate_phone() {
  local phone digits
  phone="$1"
  [[ -z "$phone" ]] && return 1

  # Accept only valid characters
  echo "$phone" | grep -Eq '^[+0-9][0-9 +()-]*$' || return 1

  # Count digits only (must be 8–15 digits)
  digits=$(echo "$phone" | tr -cd '0-9')

  (( ${#digits} >= 8 && ${#digits} <= 15 )) || return 1

  return 0
}

validate_date() {
  [[ "$1" =~ ^[0-9]{8}$ ]] || return 1
  date -d "${1:4:4}-${1:2:2}-${1:0:2}" +"%Y%m%d" &>/dev/null
}

validate_time() {
  [[ "$1" =~ ^[0-9]{4}$ ]] || return 1
  date -d "${1:0:2}:${1:2:2}" +"%H%M" &>/dev/null
}

write_metadata() {
  local file="metadata.txt"
  local varname value

  > "$file"   # truncate/create file

  for varname in "$@"; do
    # indirect expansion to get the value of the variable whose name is $varname
    value="${!varname}"
    echo "$varname=\"$val\"" >> "$file"
  done
}

generate_contact_index() {
  local contacts=("$@")
  local single_contact_mode=false
  local page_title="📇 Contacts Share"
  local main_heading="<h1>🧑‍ All Contacts</h1>"
  local contact_name

  if [[ "${#contacts[@]}" -eq 1 ]]; then
    single_contact_mode=true
    contact_name="${contacts[0]}"
    page_title="Contact: $contact_name"
    main_heading="<h1>👤 $contact_name</h1>"
  fi

  {
    cat <<EOF
<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8" />
  <title>$page_title</title>
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <style>
    body { font-family: sans-serif; margin: 2em; background-color: #f9f9f9; line-height: 1.6; }
    h1 { font-size: 1.6em; color: #333; }
    input[type="text"] {
      padding: 0.5em; font-size: 1em; margin: 0.5em 0 1em 0; width: 100%; max-width: 400px;
    }
    ul { list-style-type: none; padding-left: 0; }
    li {
      margin: 1em 0; padding: 0.8em; background: #fff; border-radius: 6px;
      box-shadow: 0 0 5px rgba(0,0,0,0.1);
    }
    a { text-decoration: none; color: #0077cc; font-size: 1.05em; }
    .preview { font-size: 0.9em; margin-top: 0.3em; color: #333; }
    .actions { margin-top: 0.5em; }
    .actions a {
      display: inline-block; margin-right: 1em; color: #0066aa;
    }
    .contact-title { display: flex; align-items: center; }
    .contact-title img { margin-right: 1em; width: 50px; height: 50px; border-radius: 4px; }
  </style>
</head>
<body>
  $main_heading
EOF

    if [[ "$single_contact_mode" == false ]]; then
      cat <<'EOF'
  <input type="text" id="search" placeholder="🔍 Search contacts..." onkeyup="filterContacts()" />
EOF
    fi

    echo "<ul id=\"contactList\">"

    # Define Social Arrays
    declare -A social_icons
    social_icons=(
      ["facebook"]="👥" ["instagram"]="📸" ["x"]="✖️" ["t.me"]="📬"
      ["tiktok"]="🎵" ["youtube"]="📺" ["github"]="💻" ["linkedin"]="💼"
    )

    declare -A social_labels
    social_labels=(
      ["facebook"]="Facebook" ["instagram"]="Instagram" ["x"]="X (Twitter)" ["t.me"]="Telegram"
      ["tiktok"]="TikTok" ["youtube"]="YouTube" ["github"]="GitHub" ["linkedin"]="LinkedIn"
    )

    local platforms=("t.me" "facebook" "instagram" "x" "tiktok" "youtube" "github" "linkedin")

    for contact in "${contacts[@]}"; do
      local meta_file vcf_file html_file qr_file
      if [[ "$single_contact_mode" == true ]]; then
        meta_file="metadata.txt"
        vcf_file="${contact}.vcf"
        html_file="${contact}.html"
        qr_file="${contact}.vcf.png"
      else
        meta_file="${contact}/metadata.txt"
        vcf_file="${contact}/${contact}.vcf"
        html_file="${contact}/${contact}.html"
        qr_file="${contact}/${contact}.vcf.png"
      fi

      NAME="$contact"
      unset PHONE EMAIL ORGANIZATION TITLE WEBSITE ADDRESS NOTES WHATSAPP SOCIAL
      local PHONE EMAIL ORGANIZATION TITLE WEBSITE ADDRESS NOTES WHATSAPP SOCIAL
      [[ -f "$meta_file" ]] && source "$meta_file"

      # --- CONSOLIDATED phone display logic ---
      local phone_display cleaned_phone address_display email_display

      phone_display="${PHONE:-—}"

      if [[ -n "$PHONE" ]]; then
        cleaned_phone="${PHONE//[+ -]/}"
        phone_display+=" <a href=\"tel:$cleaned_phone\"> 📞 </a>"
        phone_display+=" <a href=\"sms:$cleaned_phone\"> ✉️  </a>"
      fi

      if [[ -n "$WHATSAPP" ]]; then
        if [[ "$WHATSAPP" == https://wa.me/* ]]; then
          whatsapp_display=" <a href=\"$WHATSAPP\" target=\"_blank\">WhatsApp</a>"
        fi
      fi

      address_display="${ADDRESS:-—}"
      if [[ "$ADDRESS" == http* ]]; then
        address_display="<a href=\"$ADDRESS\" target=\"_blank\">View on Map</a>"
      fi

      email_display="${EMAIL:-—}"
      if [[ -n "$EMAIL" ]]; then
        email_display="<a href=\"mailto:$EMAIL\">$EMAIL</a>"
      fi

      # --- CONSOLIDATED social links logic ---
      local social_links=()
      if [[ -n "$SOCIAL" ]]; then
        IFS='|' read -r -a social_links <<< "$SOCIAL"
      fi

      local social_display=""
      local social_label social_icon

      for link in "${social_links[@]}"; do
        social_label="Social Profile"
        social_icon=""
        for platform in "${platforms[@]}"; do
          if [[ "$link" == *"$platform"* ]]; then
            social_label="${social_labels[$platform]}"
            social_icon="${social_icons[$platform]}"
            break
          fi
        done
        social_display+="<a href=\"$link\" target=\"_blank\">$social_label $social_icon</a>"
      done

      cat <<EOF
    <li class="contact">
      <div class="contact-title">
        $([[ -f "$qr_file" ]] && echo "<img src=\"$qr_file\" alt=\"QR Code\">")
        <strong>${NAME}</strong>
      </div>
      <div class="preview">
        <div>🏢 ${ORGANIZATION:-—}</div>
        <div>🎓 ${TITLE:-—}</div>
        <div>📞 ${phone_display}</div>
        <div>💬 ${whatsapp_display}</div>
        <div>📧 ${email_display}</div>
        <div>📍 ${address_display}</div>
        <div>🌐 ${WEBSITE:+<a href="$WEBSITE" target="_blank">$WEBSITE</a>}</div>
        <div>🔗 ${social_display}</div>
        <div>📝 ${NOTES}</div>
      </div>
      <div class="actions">
        $([[ -f "$vcf_file" ]] && echo "<a href=\"$vcf_file\" download>📥 Download vCard</a>")
        $([[ -f "$vcf_file" ]] && echo "<a class=\"gcontact\" data-src=\"$vcf_file\">➕ Add to Google Contacts</a>")
        $([[ -f "$html_file" ]] && echo "<a href=\"$html_file\">🔎 View html file</a>")
      </div>
    </li>
EOF
    done

    cat <<'EOF'
  </ul>

  <script>
    async function fetchVcards() {
      const items = document.querySelectorAll(".gcontact");
      for (let link of items) {
        const url = link.dataset.src;
        try {
 	  const res = await fetch(url);
	  const text = await res.text();
	  const b64 = btoa(text);
 	  link.href = "data:text/vcard;base64," + b64;
	} catch (err) {
	  console.error("Failed to fetch vCard:", err);
	  link.textContent = "❌ Failed to add";
	}
      }
    }
    function filterContacts() {
      const term = document.getElementById("search").value.toLowerCase();
      document.querySelectorAll("#contactList li").forEach(li => {
 	const text = li.textContent.toLowerCase();
	li.style.display = text.includes(term) ? "" : "none";
      });
    }
    window.onload = fetchVcards;
  </script>

  </body>
  </html>
EOF
  } > index.html
}

generate_file() {
  local name ext file meta_file icon payload
  name="$1"
  ext="$2"

  file="${name}.${ext}"
  meta_file="metadata.txt"

  if [[ ! -f "$meta_file" ]]; then
    ui_msgbox "❌  Metadata file missing for '$name'!"
    return 1
  fi

  # Skip regeneration if up-to-date and QR present
  if [[ -f "$file" && -f "$file.png" && "$file" -nt "$meta_file" && "$file.png" -nt "$file" ]]; then
    return 0
  fi


  unset NAME PHONE EMAIL ORG TITLE WEBSITE ADDRESS NOTES BIRTHDAY SOCIAL WHATSAPP
  unset SUMMARY START_DATE START_TIME END_DATE END_TIME TIMEZONE LOCATION DESCRIPTION ORGANIZER REMINDER

  local NAME PHONE EMAIL ORG TITLE WEBSITE ADDRESS NOTES BIRTHDAY SOCIAL WHATSAPP
  local SUMMARY START_DATE START_TIME END_DATE END_TIME TIMEZONE LOCATION DESCRIPTION ORGANIZER REMINDER

  source "$meta_file"
  case "$ext" in
    vcf)
      {
        echo "BEGIN:VCARD"
        echo "VERSION:3.0"
        echo "FN:$NAME"
        echo "N:$NAME;;;;"
        echo "TEL;TYPE=CELL:$PHONE"
        [[ -n "$EMAIL" ]] && echo "EMAIL;TYPE=INTERNET:$EMAIL"
        [[ -n "$ORG" ]] && echo "ORG:$ORG"
        [[ -n "$TITLE" ]] && echo "TITLE:$TITLE"
        [[ -n "$WEBSITE" ]] && echo "URL:$WEBSITE"
        [[ -n "$ADDRESS" ]] && echo "ADR;TYPE=HOME:;;$ADDRESS;;;;"
        [[ -n "$NOTE" ]] && echo "NOTE:$NOTE"
        [[ -n "$BIRTHDAY" ]] && echo "BDAY:$BIRTHDAY"
        [[ -n "$SOCIAL" ]] && echo "X-SOCIALPROFILE:$SOCIAL"
        [[ -n "$WHATSAPP" ]] && echo "X-WHATSAPP:$WHATSAPP"
        echo "END:VCARD"
      } > "$file"

      icon="contact"
      ;;

    ics)
      local uid=$(uuidgen)
      local dtstamp=$(date -u +"%Y%m%dT%H%M%SZ")
      local start_time_full="${START_TIME}00"
      local end_time_full="${END_TIME}00"

      {
	echo "BEGIN:VCALENDAR"
	echo "VERSION:2.0"
	echo "PRODID:-//QRMe//EN"
	echo "CALSCALE:GREGORIAN"
	echo "METHOD:PUBLISH"
	echo "BEGIN:VEVENT"
	echo "UID:$uid"
	echo "DTSTAMP:$dtstamp"
	echo "SUMMARY:$SUMMARY"
 	echo "DTSTART;TZID=$TIMEZONE:${START_DATE}T${start_time_full}"
	echo "DTEND;TZID=$TIMEZONE:${END_DATE}T${end_time_full}"
 	[[ -n "$LOCATION" ]] && echo "LOCATION:$LOCATION"
 	[[ -n "$DESCRIPTION" ]] && echo "DESCRIPTION:$DESCRIPTION"
	[[ -n "$ORGANIZER" ]] && echo "ORGANIZER;CN=Organizer:mailto:$ORGANIZER"
	echo "BEGIN:VALARM"
	echo "TRIGGER:-PT${REMINDER}M"
	echo "ACTION:DISPLAY"
	echo "END:VALARM"
	echo "END:VEVENT"
	echo "END:VCALENDAR"
      } > "$file"

      icon="calendar"
  esac

  ui_msgbox "✅  Generated: $file"

  payload=$(cat "$file")
  generate_qr "$payload" "$icon" "$file.png"
}

share_form() {
  local type name ext dir file meta_file
  type="$1"       # contact or event
  name="$2"       # contact name or event name

  case "$type" in
    contact)
      ext="vcf"
      dir="$CONTACTS_DIR/$name" ;;
    event)
      ext="ics"
      dir="$EVENTS_DIR/$name" ;;
    *)
      ui_msgbox "❌  Unknown type: ${type} !"
      return 1 ;;
  esac

  file="${name}.${ext}"
  meta_file="metadata.txt"

  is_exist "$dir" || return 1

  (
    enter_or_create "$dir"
    if ! check_and_clean ; then
      echo "❌  Failed directory check"
      return 1
    fi

    # Skip regeneration if up-to-date and files present
    if [[ ! -f "$file" || ! -f "$file.png" || ! -f "$meta_file" || "$file" -ot "$meta_file" || "$file.png" -ot "$file" ]]; then
      generate_file "$name" "$ext" || return 1
    fi

    echo "📄  Generating index.html for single $type ..."
    generate_${type}_index "$name" && start_server || return 1
  ) || return 1
}

fill_form() {
  local type oldname oldmeta_file dir
  local ext tool filename

  type="$1"  # contact vcard event
  oldname="$2" # Optional edit mode
  dir="$3" # Optional change of output dir
  oldmeta_file="${old_name}/metadata.txt"


  unset NAME PHONE EMAIL ORG TITLE WEBSITE ADDRESS NOTES BIRTHDAY SOCIAL WHATSAPP
  unset SUMMARY START_DATE START_TIME END_DATE END_TIME TIMEZONE LOCATION DESCRIPTION ORGANIZER REMINDER
  local NAME PHONE EMAIL ORG TITLE WEBSITE ADDRESS NOTES BIRTHDAY SOCIAL WHATSAPP
  local SUMMARY START_DATE START_TIME END_DATE END_TIME TIMEZONE LOCATION DESCRIPTION ORGANIZER REMINDER

  # Load old metadata if editing
  if [[ -n "$oldname" ]]; then
    if [[ ! -f "$oldmeta_file" ]]; then
      ui_msgbox "❌  Editing Cancelled. Metadata missing for '$oldname'!"
      return 1
    fi
    source "$oldmeta_file"
  fi

  case "$type" in
    contact|vcard)
      # Set defaults if not loaded
      NAME="${NAME:-$old_name}"
      PHONE="${PHONE:-}"
      EMAIL="${EMAIL:-}"
      ORG="${ORG:-}"
      TITLE="${TITLE:-}"
      WEBSITE="${WEBSITE:-}"
      ADDRESS="${ADDRESS:-}"
      NOTES="${NOTES:-}"
      BIRTHDAY="${BIRTHDAY:-}"
      SOCIAL="${SOCIAL:-}"
      WHATSAPP="${WHATSAPP:-}"

      [[ "$type" == contact ]] && tool="Contact"
      [[ "$type" == vcard ]] && tool="Business Card"
      ext="vcf"
      ;;

    event)
      SUMMARY="${SUMMARY:-}"
      START_DATE="${START_DATE:-}"
      START_TIME="${START_TIME:-}"
      END_DATE="${END_DATE:-}"
      END_TIME="${END_TIME:-}"
      TIMEZONE="${TIMEZONE:-UTC}"
      LOCATION="${LOCATION:-}"
      DESCRIPTION="${DESCRIPTION:-}"
      ORGANIZER="${ORGANIZER:-}"
      REMINDER="${REMINDER:-30}"

      tool="Calendar"
      ext="ics"
      ;;
  esac

  NAME="$(get_unique_name "$tool" "$NAME")" || return 1

  # Determine output_dir if not given
  if [[ -z "$dir" ]]; then
    dir="$NAME"
    [[ "$type" == vcard ]] && dir="vcard_${NAME}"
  fi

  enter_or_create "$dir"

  case "$type" in
    contact|vcard) # Contact form
      # Phone number input with validation
      while true; do
	get_input "$tool" "📞 Phone Number (e.g. +201005491790):" "$PHONE" "true" || return 1
	PHONE="$INPUT"
	validate_phone "$PHONE" && break
	ui_msgbox "⚠️  Invalid phone number format."
      done

      while true; do
        get_input "$tool" "💬 Whatsapp Number (Change if different, leave empty if you dont want to add it" "$PHONE" || break
        local whatsapp="$INPUT"
        validate_phone "$whatsapp" && break
        ui_msgbox "⚠️  Invalid phone number format."
      done

      # Generate WhatsApp number from phone digits only
      if [[ -n "$whatsapp" ]] && echo "$whatsapp" | grep -qE '^[0-9+() -]+$'; then
	whatsapp=$(echo "$whatsapp" | sed 's/[^0-9]//g')
	WHATSAPP="https://wa.me/${whatsapp}"
      fi

      # Email input with validation (optional)
      while true; do
	get_input "$tool" "📧 Email (optional):" "$EMAIL" || break
	EMAIL="$INPUT"
	[[ -n "$EMAIL" ]] && validate_email "$EMAIL" && break
	ui_msgbox "⚠️  Invalid email format."
      done

      # Website input with validation (optional)
      while true; do
	get_input "$tool" "🌐 Website (optional):" "$WEBSITE" || break
	WEBSITE="$INPUT"
        [[ ! "$WEBSITE" =~ ^https?:// ]] && WEBSITE="https://$WEBSITE"
	break
      done

      # Other fields (simple input, no validation)
      get_input "$tool" "🏢 Organization (optional):" "$ORG"
      ORG="$INPUT"
      get_input "$tool" "💼 Title (optional):" "$TITLE"
      TITLE="$INPUT"
      get_input "$tool" "🏠 Address (optional): (Type your address details or paste Google Maps link" "$ADDRESS"
      ADDRESS="$INPUT"
      get_input "$tool" "📝 Notes (optional):" "$NOTES"
      NOTES="$INPUT"

      # Birthday input (optional, no validation loop here)
      get_input "$tool" "🎂 Birthday (DD-MM-YYYY) (optional):" "$BIRTHDAY"
      BIRTHDAY="$INPUT"

      # Social Profile URL input with validation (optional)
      while true; do
	get_input "$tool" "🔗 Social Profile URL: (paste facebook or other social profile link (optional):" "$SOCIAL" || break
	SOCIAL="$INPUT"
	[[ "$SOCIAL" =~ ^https?:// ]] && break
        ui_msgbox "⚠️  Invalid social profile URL."
      done
     write_metadata \
  NAME PHONE EMAIL ORG TITLE \
  WEBSITE ADDRESS NOTES BIRTHDAY \
  SOCIAL WHATSAPP
      ;;

    event) # Event form
      get_input "$tool" "Summary or Title:" "$SUMMARY"
      SUMMARY="${INPUT:-Untitled Event}"

      # Dates input with validation loops
      local var
      for var in START_DATE END_DATE; do
	while true; do
	  get_input "$tool" "$([ "$var" = START_DATE ] && echo "Start Date" || echo "End Date") (DDMMYYYY):" "$(date -d "${!var}" +"%d%m%Y" 2>/dev/null)" "true" || return 1

	  if validate_date "$INPUT"; then
	    # Convert DDMMYYYY to YYYYMMDD
            converted=$(date -d "${INPUT:4:4}-${INPUT:2:2}-${INPUT:0:2}" +%Y%m%d)
            printf -v "$var" '%s' "$converted"

	    # If this is END_DATE, check if it's >= START_DATE
	    if [[ "$var" == "END_DATE" && "$END_DATE" < "$START_DATE" ]]; then
	      ui_msgbox "❌  End date must be the same or later than start date."
	      continue
	    fi
            break
	  fi

	  ui_msgbox "❌  Invalid date format."
	done
      done

      # Times input with validation
      for var in START_TIME END_TIME; do
        while true; do
	  get_input "$tool" "$([ "$var" = START_TIME ] && echo "Start Time" || echo "End Time") (HHMM):" "${!var}" "true" || return 1

	  if validate_time "$INPUT"; then
	    printf -v "$var" '%s' "$INPUT"

            # Only check order if dates are the same
	    if [[ "$var" == "END _TIME" && "$END_DATE" == "$START_DATE" && "$END_TIME" < "$START_TIME" ]]; then
	      ui_msgbox "❌  End time must be ≥ start time on the same date."
	      continue
	    fi
	    break
	  fi

	  ui_msgbox "❌  Invalid time format."
        done
      done

      get_input "$tool" "Timezone:" "$TIMEZONE" && TIMEZONE="$INPUT"
      TIMEZONE="${TIMEZONE:-UTC}"

      get_input "$tool" "Location:" "$LOCATION" && LOCATION="$INPUT"
      get_input "$tool" "Description:" "$DESCRIPTION" && DESCRIPTION="$INPUT"
      get_input "$tool" "Organizer Email:" "$ORGANIZER" && ORGANIZER="$INPUT"
      get_input "$tool" "Reminder (minutes):" "$REMINDER" && REMINDER="$INPUT"

     write_metadata \
  NAME SUMMARY START_DATE START_TIME \
  END_DATE END_TIME TIMEZONE LOCATION \
  DESCRIPTION ORGANIZER REMINDER
      ;;
  esac

  # Generate files & optionally share
  filename="$NAME"
  [[ "$type" == vcard ]] && filename="vcard_${NAME}"

  if ! generate_file "$filename" "$ext"; then
    ui_msgbox "❌  Failed to generate $ext file."
    return 1
  fi

  ui_msgbox "✅  ${type^} created successfully."
  [[ "$type" == vcard ]] && return

  ui_yesno "📤  Share now ?" && share_form "$type" "$NAME" || return 1
}

show_summary() {
  local type name meta_file
  type="$1"   # contact or event
  name="$2"

  case "$type" in
    contact)
      meta_file="${CONTACTS_DIR}/${name}/metadata.txt" ;;
    event)
      meta_file="${CALENDAR_DIR}/${name}/metadata.txt" ;;
    *)
      ui_msgbox "❌  Unknown type: ${type} !"
      return 1 ;;
  esac

  [[ -f "$meta_file" ]] && source "$meta_file" || {
    ui_msgbox "❌  Metadata missing for $type '$name'!"
    return 1
  }

  case "$type" in
    contact)
      ui_msgbox "
👤  Name: $NAME
📞  Phone: $PHONE
📧  Email: $EMAIL
🏢  Organization: $ORGANIZATION
💼  Title: $TITLE
🌐  Website: $WEBSITE
📍  Address: $ADDRESS
📓  Notes: ${NOTES:0:100}...
🎂  Birthday: $BIRTHDAY
💬  Social: $SOCIAL
📱  WhatsApp: $WHATSAPP
" "👤  Contact Summary: ${name}"
      ;;

    event)
      ui_msgbox "
📅  Title: $SUMMARY
📆  Start: ${START_DATE} at ${START_TIME}
📆  End:   ${END_DATE} at ${END_TIME}
🌍  Timezone: $TIMEZONE
📍  Location: $LOCATION
📝  Description: ${DESCRIPTION:0:120}...
📩  Organizer: $ORGANIZER
⏰  Reminder: $REMINDER mins before
" "📖  Event Summary: ${name}"
      ;;
  esac
}

share_offline() {
  local type name file payload
  type="$1"   # contact or event
  name="$2"

  case "$type" in
    contact)
      file="${CONTACTS_DIR}/${name}/${name}.vcf" ;;
    event)
      file="${CALENDAR_DIR}/${name}/${name}.ics"
      type="calendar" ;;
    *)
      ui_msgbox "❌  Unknown type ${type} !"
      return 1 ;;
  esac

  is_exist -f "$file" || return 1

  payload=$(cat "$file")
  build_qr "$name" "$payload" "$type" "$file.png" || return 1
}

manage_contacts_list() {
  local contact action

  while true; do
    contact=$(select_item_from_list "$CONTACTS_DIR" "subdirs" "🧑‍ 🧰  Contacts Management" "🔘  Select a contact to manage:") || return 1
    [[ -z "$contact" ]] && return

    while true; do
      action=$(ui_menu "🧑‍  Contact: $contact" "Choose action:" \
        1 "📖  Show Contact Details" \
        2 "🔳  Share as Offline QR (.ics)" \
        3 "🌐  Share via http Server" \
        4 "📝  Edit This Contact" \
        5 "🚮  Delete This Contact")

      [[ -z "$action" ]] && break

      case "$action" in
        1) show_summary "contact" "$contact";;
        2) share_offline "contact" "$contact" ;;
        3) share_form "contact" "$contact" ;;
        4) fill_form "Contact" "$contact" && break ;;
	5) delete_selected "$contact" ;;
      esac
    done
  done
}

add_new_contact() {
  fill_form "contact"
}

import_form() {
  local ext="$1" # contact or event
  local type begin_tag check_field base_dir tool

  case "$ext" in
    vcf)
      begin_tag="BEGIN:VCARD"
      check_field="FN:"
      type="contact"
      tool="Contact"
      ;;
    ics)
      ext="ics"
      begin_tag="BEGIN:VEVENT"
      check_field="SUMMARY:"
      type="event"
      tool="Calendar"
      ;;
    *)
      ui_msgbox "❌  Unsupported ext '$ext' !"
      return 1
      ;;
  esac

  local file count NAME
  file=$(ui_fselect "📥  Import .$ext File" "$BASE_DIR") || return

  is_exist -f "$file" || return 1

  if ! grep -q "$begin_tag" "$file" || ! grep -q "$check_field" "$file"; then
    ui_msgbox "❌  Not a valid .$ext file ($begin_tag/$check_field missing !)."
    return 1
  fi

  ui_msgbox "📥  Parsing $file ..."

  count=$(grep -c "^$begin_tag" "$file")
  if (( count > 1 )); then
    ui_msgbox "⚠️  File contains $count ${type^}(s). Only the FIRST will be imported for now."
  fi

  NAME=$(get_unique_name "$tool") || return 1

  (
    enter_or_create "$NAME" || return 1
    case "$ext" in
      vcf)
        unset FN EMAIL TEL ORG TITLE NOTE
	local FN EMAIL TEL ORG TITLE NOTE
	FN=$(grep -m1 '^FN:' "$file" | sed 's/^FN://')
	EMAIL=$(grep -m1 '^EMAIL' "$file" | sed 's/^.*://')
	TEL=$(grep -m1 '^TEL' "$file" | sed 's/^.*://')
	ORG=$(grep -m1 '^ORG:' "$file" | sed 's/^ORG://')
	TITLE=$(grep -m1 '^TITLE:' "$file" | sed 's/^TITLE://')
	NOTE=$(grep -m1 '^NOTE:' "$file" | sed 's/^NOTE://')

	write_metadata NAME FN EMAIL TEL ORG TITLE NOTE
        ;;

      ics)
        unset TITLE DESCRIPTION LOCATION DTSTART DTEND ORGANIZER START_DATE START_TIME END_DATE END_TIME TIMEZONE
	local TITLE DESCRIPTION LOCATION DTSTART DTEND ORGANIZER START_DATE START_TIME END_DATE END_TIME TIMEZONE
	TITLE=$(grep -m1 '^SUMMARY:' "$file" | sed 's/^SUMMARY://')
	DESCRIPTION=$(grep -m1 '^DESCRIPTION:' "$file" | sed 's/^DESCRIPTION://')
	LOCATION=$(grep -m1 '^LOCATION:' "$file" | sed 's/^LOCATION://')
	ORGANIZER=$(grep -m1 '^ORGANIZER.*mailto:' "$file" | sed 's/.*mailto://')
	DTSTART=$(grep -m1 '^DTSTART' "$file" | cut -d: -f2)
	DTEND=$(grep -m1 '^DTEND' "$file" | cut -d: -f2)
	if [[ "$DTSTART" =~ ^([0-9]{8})T([0-9]{4}) ]]; then
	  START_DATE="${BASH_REMATCH[1]}"
	 vSTART_TIME="${BASH_REMATCH[2]}"
	fi
	if [[ "$DTEND" =~ ^([0-9]{8})T([0-9]{4}) ]]; then
	  END_DATE="${BASH_REMATCH[1]}"
	  END_TIME="${BASH_REMATCH[2]}"
	fi
	TIMEZONE=$(grep -m1 '^DTSTART;TZID=' "$file" | sed -n 's/^DTSTART;TZID=\([^:]*\):.*/\1/p')
	TIMEZONE="${TIMEZONE:-UTC}"
	REMINDER="30"

	write_metadata \
  NAME TITLE START_DATE START_TIME \
  END_DATE END_TIME TIMEZONE LOCATION \
  DESCRIPTION ORGANIZER REMINDER
        ;;
    esac

    generate_file "$NAME" "$ext" || return 1
    ui_msgbox "✅  Imported and saved as '$NAME'."
    ui_yesno "📤  Share this ${type^} now ?" && share_form "$type" "$NAME"
  )
}

import_vcf_file() {
  import_form "vcf"
}

share_all_form() {
  local base_dir="$1"      # e.g., "$CONTACTS_DIR" or "$CALENDAR_DIR"
  local ext="$2"           # e.g., "vcf" or "ics"
  local index_func="$3"    # e.g., generate_contact_index or generate_event_index

  enter_or_create "$base_dir"
  ! list_items "subdirs" && return 1

  if ! check_and_clean ; then
    echo "❌  Failed directory check"
    return 1
  fi

  echo "🔄  Regenerating all files..."
  for dir in "${subdirs[@]}"; do
    (
      enter_or_create "$dir"
      generate_file "$dir" "$ext"
    )
  done

  echo "📄  Generating index.html for all files..."
  "$index_func" "${subdirs[@]}" && start_server || return 1
}

share_all_contacts() {
  share_all_form "$CONTACTS_DIR" "vcf" generate_contact_index
}

contacts_options=(
  [1]="➕  Add New Contact"
  [2]="📥  Import External .vcf File"
  [3]="🧰  Manage Contacts List"
  [4]="🌐  Share All Contacts"
)

contacts_actions=(
  [1]=add_new_contact
  [2]=import_vcf_file
  [3]=manage_contacts_list
  [4]=share_all_contacts
)

#################################

generate_event_index() {
  local events=("$@")
  local single_event_mode=false

  [[ "${#events[@]}" -eq 1 ]] && single_event_mode=true

  {
    cat <<EOF
<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8">
  <title>📅 Calendar Events</title>
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <style>
    body { font-family: sans-serif; margin: 2em; background-color: #f9f9f9; line-height: 1.6; }
    h1 { font-size: 1.6em; color: #333; }
    input[type="text"], input[type="date"] {
      padding: 0.5em; font-size: 1em; margin: 0.5em 0.5em 1em 0;
    }
    button { padding: 0.5em 1em; font-size: 1em; cursor: pointer; }
    ul { list-style-type: none; padding-left: 0; }
    li {
      margin: 1em 0; padding: 0.8em; background: #fff; border-radius: 6px;
      box-shadow: 0 0 5px rgba(0,0,0,0.1);
    }
    a { text-decoration: none; color: #0077cc; font-size: 1.05em; }
    .preview { font-size: 0.9em; margin-top: 0.3em; color: #333; }
    .actions { margin-top: 0.5em; }
    .actions a { display: inline-block; margin-right: 1em; color: #0066aa; }
    .event-title { display: flex; align-items: center; gap: 0.6em; }
    .event-title img { max-height: 1.2em; vertical-align: middle; }
    .expired { opacity: 0.5; }
  </style>
</head>
<body>
  <h1>📅 Calendar Events</h1>

  <div style="margin-bottom: 1em;">
    <label>
      <input type="checkbox" id="hideExpired" />
      Hide expired events
    </label>

    <button id="toggleSort" style="margin-left: 1em;">Sort: Ascending</button>
  </div>
EOF

    if [[ "$single_event_mode" == false ]]; then
      cat <<'EOF'
      <input type="text" id="search" placeholder="🔍 Search events..." onkeyup="filterEvents()"><br>
      From: <input type="date" id="from"> To: <input type="date" id="to">
      <button onclick="filterByDate()">Filter</button>
      <button onclick="document.getElementById('from').value='';document.getElementById('to').value='';filterByDate();">
      Clear Date Filter
      </button>
EOF
    fi

    echo "<ul id=\"eventList\">"

    local ics_file qr_file
    for event in "${events[@]}"; do
      if [[ "$single_event_mode" == true ]]; then
        ics_file="${event}.ics"
        qr_file="${event}.ics.png"
      else
        ics_file="${event}/${event}.ics"
        qr_file="${event}/${event}.ics.png"
      fi
      [[ -f "$ics_file" ]] || continue

      cat <<EOF

      <li class="event">
        <div class="event-header" style="display: flex; align-items: center; gap: 1em;">
          $([[ -f "$qr_file" ]] && echo "<img src=\"$qr_file\" alt=\"QR Code\" style=\"width: 64px; height: 64px;\">")
          <strong style="font-size: 1.2em;">$event</strong>
        </div>
        <div class="preview" data-src="$ics_file">⏳ Loading preview...</div>
        <div class="actions">
          <a href="$ics_file" download>📥 Download .ics</a>
          <a class="gcal" data-src="$ics_file">📆 Add to Google Calendar</a>
        </div>
      </li>
EOF
    done

    cat <<'EOF'
  </ul>
<script>
  async function fetchPreviews() {
    const items = document.querySelectorAll(".preview");

    for (let div of items) {
      const url = div.dataset.src;
      try {
	const res = await fetch(url);
 	const text = await res.text();

	const summary = (text.match(/SUMMARY:(.+)/) || [])[1] || "No summary";
 	const start = (text.match(/DTSTART(?:;[^:]+)?:([0-9TZ]+)/) || [])[1] || "";
	const end = (text.match(/DTEND(?:;[^:]+)?:([0-9TZ]+)/) || [])[1] || "";
	const location = (text.match(/LOCATION:(.+)/) || [])[1] || "";
	const organizer = (text.match(/ORGANIZER.*mailto:(.+)/) || [])[1] || "";
	const description = (text.match(/DESCRIPTION:(.+)/) || [])[1] || "";
	const timezone = (text.match(/DTSTART;TZID=([^:]+):/) || [])[1] || "";
	const reminder = (text.match(/TRIGGER:-PT(\d+)M/) || [])[1] || "";

	function formatDate(icsString) {
	  const parts = icsString.match(/^(\d{4})(\d{2})(\d{2})T?(\d{2})(\d{2})(\d{2})?/);
	  if (!parts) return icsString;
	  const [ , y, m, d, h, min ] = parts;
	  const dateObj = new Date(`${y}-${m}-${d}T${h}:${min}:00Z`);
	  return dateObj.toLocaleString(undefined, {
 	  weekday: 'long',
 	  year: 'numeric',
	  month: 'long',
	  day: 'numeric',
	  hour: 'numeric',
	  minute: '2-digit',
	  hour12: true
          });
        }

	function getDuration(startStr, endStr) {
	  if (!startStr || !endStr) return "";

	  const parseICSDate = (str) => {
	    const parts = str.match(/^(\d{4})(\d{2})(\d{2})T?(\d{2})(\d{2})(\d{2})?/);
	    if (!parts) return null;
	    const [ , y, m, d, h, min ] = parts;
	    return new Date(`${y}-${m}-${d}T${h}:${min}:00Z`);
	  };

	  const startDate = parseICSDate(startStr);
	  const endDate = parseICSDate(endStr);
	  if (!startDate || !endDate) return "";

	  const diffMs = endDate - startDate;
	  const diffMins = Math.floor(diffMs / 60000);
	  const hrs = Math.floor(diffMins / 60);
	  const mins = diffMins % 60;

	  return hrs > 0
	    ? `${hrs} hour${hrs > 1 ? "s" : ""}${mins > 0 ? ` ${mins} min` : ""}`
	    : `${mins} min`;
	}

	let previewHTML = `<strong>${summary}</strong><br>`;
	if (start) {
	  previewHTML += `🕒 From: ${formatDate(start)}<br>`;
	  div.setAttribute("data-start", start);
	}

	if (end) {
	  previewHTML += `⏳ To: ${formatDate(end)}<br>`;
	  div.setAttribute("data-end", start);
	}
	const duration = getDuration(start, end);
	if (duration) {
	  previewHTML += `📅 Duration: ${duration}<br>`;
	}
	if (description) {
	  const shortDesc = description.length > 150 ? description.slice(0, 150) + "…" : description;
          previewHTML += `💬 <span class="desc-short">${shortDesc}</span>`;
	  if (description.length > 150) {
            previewHTML += ` <a href="#" class="toggle-desc" style="font-size:0.9em;">[more]</a>`;
            previewHTML += `<span class="desc-full" style="display:none;">${description}</span><br>`;
          } else {
            previewHTML += `<br>`;
          }
	}

	if (timezone) previewHTML += `🌍 Timezone: ${timezone}<br>`;
	if (reminder) previewHTML += `⏰ Reminder: ${reminder} min before<br>`;

	if (location) {
	  const locDecoded = decodeURIComponent(location).replace(/\\[;,n]/g, " ").trim();
	  previewHTML += /^https?:\/\//i.test(locDecoded)
	  ? `📍 <a href="${locDecoded}" target="_blank">View Location</a><br>`
	  : `📍 ${locDecoded}<br>`;
	}

	if (organizer) {
	  previewHTML += `📩 <a href="mailto:${organizer}">${organizer}</a><br>`;
	}

	div.innerHTML = previewHTML;

	const gcalLink = div.parentElement.querySelector(".gcal");
	if (gcalLink) {
	  const gcalURL = `https://calendar.google.com/calendar/render?action=TEMPLATE`
	    + `&text=${encodeURIComponent(summary)}`
	    + (start ? `&dates=${formatGCalDate(start)}/${formatGCalDate(end || start)}` : "")
	    + (location ? `&location=${encodeURIComponent(location)}` : "")
	    + `&details=${encodeURIComponent(description || 'Imported from .ics file')}`;
	  gcalLink.href = gcalURL;
	  gcalLink.target = "_blank";
	}

      } catch (err) {
        div.innerHTML = "❌ Failed to load event preview";
      }
    }

    document.querySelectorAll('.toggle-desc').forEach(link => {
      link.addEventListener('click', function (e) {
        e.preventDefault();
        const full = this.nextElementSibling;
        const short = this.previousElementSibling;
        if (full.style.display === "none") {
          full.style.display = "inline";
          short.style.display = "none";
          this.textContent = "[less]";
        } else {
          full.style.display = "none";
          short.style.display = "inline";
          this.textContent = "[more]";
        }
      });
    });
  }

  function formatGCalDate(dateStr) {
    const parts = dateStr.match(/^(\d{4})(\d{2})(\d{2})T?(\d{2})(\d{2})(\d{2})?/);
    if (!parts) return dateStr;
    return `${parts[1]}${parts[2]}${parts[3]}T${parts[4]}${parts[5]}00Z`;
  }

  function filterEvents() {
    const term = document.getElementById("search")?.value.toLowerCase() || "";
    document.querySelectorAll("#eventList li").forEach(li => {
      const text = li.textContent.toLowerCase();
      li.style.display = text.includes(term) ? "" : "none";
    });
  }

  function filterByDate() {
    const from = document.getElementById("from").value;
    const to = document.getElementById("to").value;

    document.querySelectorAll(".event").forEach(li => {
      const start = li.querySelector(".preview")?.dataset.start;
      if (!start) {
	li.style.display = "none";
	return;
      }

      const y = start.slice(0, 4);
      const m = start.slice(4, 6);
      const d = start.slice(6, 8);
      const eventDate = `${y}-${m}-${d}`;

      const isAfterFrom = !from || eventDate >= from;
      const isBeforeTo = !to || eventDate <= to;

      li.style.display = isAfterFrom && isBeforeTo ? "" : "none";
    });
  }

  let sortAscending = true;

  function sortEvents() {
    const ul = document.getElementById("eventList");
    const events = Array.from(ul.querySelectorAll(".event"));

    events.sort((a, b) => {
      const aStart = a.querySelector(".preview")?.dataset.start || "";
      const bStart = b.querySelector(".preview")?.dataset.start || "";
      return sortAscending
      ? aStart.localeCompare(bStart)
      : bStart.localeCompare(aStart);
    });

    events.forEach(event => ul.appendChild(event));
  }

  function markExpiredEvents() {
    const now = new Date();
    document.querySelectorAll(".event").forEach(li => {
      const startRaw = li.querySelector(".preview")?.dataset.start;
      if (!startRaw) return;

      const match = startRaw.match(/^(\d{4})(\d{2})(\d{2})T?(\d{2})(\d{2})/);
      if (!match) return;

      const [ , y, m, d, h, min ] = match;
      const startDate = new Date(`${y}-${m}-${d}T${h}:${min}:00Z`);

      if (startDate < now) {
 	const expiredBadge = document.createElement("div");
	expiredBadge.textContent = "✅ Expired";
	expiredBadge.style.color = "red";
	expiredBadge.style.fontWeight = "bold";
	expiredBadge.style.marginTop = "0.5em";

	li.classList.add("expired");
 	li.querySelector(".preview").appendChild(expiredBadge);
      }
    });
  }

  function toggleHideExpired() {
    const hide = document.getElementById("hideExpired").checked;
    document.querySelectorAll(".event.expired").forEach(li => {
      li.style.display = hide ? "none" : "";
    });
  }

  function toggleSortDirection() {
    sortAscending = !sortAscending;
    document.getElementById("toggleSort").textContent =
    Sort: ${sortAscending ? "Ascending" : "Descending"}`;
    sortEvents();
  }

  window.onload = async () => {
    await fetchPreviews();
    markExpiredEvents();
    sortEvents();

    document.getElementById("hideExpired").onchange = toggleHideExpired;
    document.getElementById("toggleSort").onclick = toggleSortDirection;
  };

</script>
</body>
</html>
EOF
  } > index.html
}

manage_events_list() {
  local event action

  while true; do
    event=$(select_item_from_list "$CALENDAR_DIR" "subdirs" "📅 🧰  Events Management" "🔘  Select an event to manage:") || return 1
    [[ -z "$event" ]] && return

    while true; do
      action=$(ui_menu "📅  $event" "🔘  Choose Action:" \
        1 "📖  Show Event Details" \
        2 "🔳  Share as Offline QR (.ics)" \
        3 "🌐  Share via http Server" \
        4 "📝  Edit This Event" \
        5 "🚮  Delete This Event")

      [[ -z "$action" ]] && return

      case "$action" in
        1) show_summary "event" "$event" ;;
        2) share_offline "event" "$event" ;;
        3) share_form "event" "$event" ;;
        4) fill_form "Calendar" "$event" && break ;;
        5) delete_selected "$event" && break ;;
      esac
    done
  done
}

import_ics_file() {
  import_form "ics"
}

add_new_event() {
  fill_form "event"
}

share_all_events() {
  share_all_form "$CALENDAR_DIR" "ics" generate_event_index
}

calendar_options=(
  [1]="➕  Add New Event"
  [2]="📥  Import External .ics File"
  [3]="🧰  Manage Events List"
  [4]="🌐  Share All Events (Full Calendar)"
)

calendar_actions=(
  [1]=add_new_event
  [2]=import_ics_file
  [3]=manage_events_list
  [4]=share_all_events
)

#################################

validate_email() {
  local email="$1"
  ! [[ $email =~ ^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$ ]] && return 1
  return 0
}

declare -A platform_icons=(
  [call]="📱"
  [sms]="💬"
  [whatsapp]="📞"
  [email]="📧"
  [location]="📍"
  [facebook]="👥"
  [instagram]="📸"
  [x]="✖️"
  [telegram]="📬"
  [linkedin]="💼"
  [github]="💻"
  [tiktok]="🎵"
  [youtube]="📺"
  [vcard]="🪪"
)

show_platforms() {
  local profile="$1"
  local target_platform="$2"  # optional

  local output dir dirname meta_file platform user_input url icon

  output="📄 Platform Details:\n────────────────────────────\n"

  shopt -s nullglob
  for dir in "$SOCIAL_DIR/${profile}"/*; do
    [[ -d "$dir" ]] || continue

    dirname=$(basename "$dir")
    # If target_platform is given, skip other directories
    [[ -n "$target_platform" && "$dirname" != "$target_platform" ]] && continue

    meta_file="$dir/metadata.txt"
    platform=""
    user_input="(❌ No Input)"
    url="(❌ No URL)"

    [[ -f "$meta_file" ]] || continue
    source "$meta_file"

    icon="${platform_icons[$platform]:-🔗}"
    output+="$icon ${platform}\n"
    output+="   👉 ${user_input}\n"
    output+="   🌐 ${url}\n"
    output+="────────────────────────────\n"

    # If showing one specific platform, stop after first match
    [[ -n "$target_platform" ]] && break
  done
  shopt -u nullglob
  ui_msgbox "$output"
}

manage_social_platforms() {
  local profile="$1"
  local platform choice action

  enter_or_create "$SOCIAL_DIR/$profile"
  while true; do
    platform=$(select_item_from_list "$SOCIAL_DIR/${profile}" "subdirs" "👥 🧰  Social Platforms Managment" "🔘 Select a platform to manage:") || return 1
    [[ -z "$platform" ]] && break

    action=$(ui_menu "Platform: $platform" "Choose action:" \
      1 "🔎  View platform QR" \
      2 "🚮  Delete Platform" \
      3 "📄  Show Metadata")
    [[ -z "$action" ]] && continue

    case "$action" in
      1) view_selected "$platform" ;;
      2) delete_selected "$platform" ;;
      3) show_platforms "$profile" "$platform" ;;
    esac
  done
}

generate_follow_me_index() {
  local profile="$1"
  enter_or_create "$SOCIAL_DIR/$profile"

  local out_dir="_follow_me"
  enter_or_create "$out_dir" && mkdir -p "images" || return 1

  if ! check_and_clean ; then
    echo "❌  Failed directory check"
    return 1
  fi

  rm -f images/*

  local css="
    body {
      font-family: Arial, sans-serif;
      background: white;
      padding: 2em;
      margin: 0;
      line-height: 1.6;
    }
    h1 {
      text-align: center;
      font-size: 2.2em;
      color: #222;
    }
    a {
      color: #0077cc;
      text-decoration: none;
    }
    a:hover {
      text-decoration: underline;
    }
    .grid {
      display: flex;
      flex-wrap: wrap;
      justify-content: center;
      gap: 1.2em;
      margin-top: 2em;
    }
    .card {
      width: 220px;
      text-align: center;
      border: 1px solid #ccc;
      padding: 1em;
      border-radius: 12px;
      background-color: #fafafa;
      box-shadow: 2px 2px 6px rgba(0,0,0,0.05);
    }
    .card img {
      width: 160px;
      height: 160px;
      margin-bottom: 0.5em;
      object-fit: contain;
      border: 1px solid #ccc;
      border-radius: 6px;
      background: white;
    }
    .label {
      font-weight: bold;
      margin-top: 0.5em;
    }
    @media print {
      body { background: white; color: black; }
      .card { page-break-inside: avoid; }
      button { display: none; }
    }
  "

  cat > index.html <<EOF
<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <title>Follow Me - $profile</title>
  <style>
  $css
  </style>
</head>
<body>
  <h1>📲 Connect With Me - $profile 📲</h1>
  <button onclick="window.print()" style="padding:10px 20px; font-size:1.1em; margin-bottom:2em; cursor:pointer;">🖨️ Print Poster</button>
  <div class="grid">
EOF

  for dir in "$SOCIAL_DIR/$profile"/*; do
    [[ -d "$dir" ]] || continue

    local dir_name meta_file img_file
    local url platform user_input safe_input safe_url

    dir_name=$(basename "$dir")
    meta_file="$dir/metadata.txt"
    img_file="$dir/${dir_name}.png"

    [[ -f "$meta_file" && -f "$img_file" ]] || continue
    source "$meta_file"

    cp "$img_file" "images/" || continue

    safe_input=$(printf '%s\n' "$user_input" | sed 's/&/\&amp;/g; s/</\&lt;/g; s/>/\&gt;/g')
    safe_url=$(printf '%s\n' "$url" | sed 's/&/\&amp;/g; s/</\&lt;/g; s/>/\&gt;/g')
    icon="${platform_icons[$platform]:-🔗}"  # default 🔗 if not found

    cat >> index.html <<EOF
    <div class="card">
      <a href="${safe_url}" target="_blank" rel="noopener noreferrer">
        <img src="images/${dir_name}.png" alt="QR Code">
      </a>
      <div class="label">${icon} ${platform^}</div>
      <div style="font-size:0.9em;">${safe_input}</div>
      <div style="margin-top:0.5em;">
        <a href="images/${dir_name}.png" download>⬇️ Download QR</a>
      </div>
    </div>
EOF

  done

  echo "  </div>" >> index.html
  echo "</body></html>" >> index.html

  echo "✅  Generated Follow Me Page"
  echo "📥  You can also download Follow Me PDF"
  echo "📰  Or print Follow Me Poster"

  start_server || return 1
}

add_new_platform() {
  local profile platforms

  profile="$1"
  enter_or_create "$SOCIAL_DIR/$profile"

  platforms=(
    1 "📱  Call"
    2 "💬  Message"
    3 "📞  WhatsApp"
    4 "📧  Email"
    5 "📍  Location"
    6 "👥  Facebook"
    7 "📸  Instagram"
    8 "✖️   X (Twitter)"
    9 "📬  Telegram"
   10 "💼  LinkedIn"
   11 "💻  GitHub"
   12 "🎵  TikTok"
   13 "📺  YouTube Channel (classic)"
   14 "📺  YouTube Handle"
   15 "🪪  Business Card (vcard)"
  )

  while true; do
    local choice idx platform_keys platform
    local base_urls input_hints user_input img_file tg_phone social_url folder

    choice=$(ui_menu "🔗  Select Platform" "🔘  Select platform to add:" "${platforms[@]}")
    [[ -z "$choice" ]] && return

    idx=$((choice - 1))

    platform_keys=(
      "call" "sms" "whatsapp" "email" "location" "facebook" "instagram" "x" "telegram" "linkedin" "github" "tiktok" "youtube" "youtube" "vcard"
    )

    platform="${platform_keys[$idx]}"

    base_urls=(
      "tel:"
      "sms:"
      "https://wa.me/"
      "mailto:"
      ""
      "https://facebook.com/"
      "https://instagram.com/"
      "https://x.com/@"
      "https://t.me/@"
      "https://linkedin.com/in/"
      "https://github.com/"
      "https://www.tiktok.com/@"
      "https://www.youtube.com/c/"
      "https://www.youtube.com/@"
    )

    input_hints=(
      "📱  Phone Number with country code (e.g. 201234567890)"
      "💬  Phone Number with country code (e.g. 201234567890)"
      "📞  WhatsApp Number with country code (e.g. 201234567890)"
      "📧  Email Address (e.g. me@example.com)"
      "📍  Location (paste google maps link)"
      "👥  Facebook Username"
      "📸  Instagram Username"
      "✖️   X (Twitter) Username"
      "📬  Telegram Username not phone"
      "💼  LinkedIn Handle"
      "💻  GitHub Username"
      "🎵  TikTok Username"
      "📺  YouTube Channel Name"
      "📺  YouTube Handle (e.g. @OpenAI)"
    )

    if [[ "$choice" -eq 15 ]]; then
      fill_form "vcard" || return 1
      # Get the first .vcf.png file in the current folder
      img_file=(*.vcf.png)
      if [[ ! -e "${img_file[0]}" ]]; then
        ui_msgbox "❌  Failed to generate Business Card"
        return 1
      fi
      mv "$img_file" "${img_file/.vcf/}"

      cat <<EOF >> metadata.txt
platform="$platform"
user_input="📸 Scan to get my Business Card"
url=""
EOF
    else
      while true; do
        INPUT=""
        get_input "Social" "📝  Enter ${input_hints[$idx]}:" "$user_input" "true" || return 1
        user_input="$INPUT"

	case "$choice" in
	  1|2|3)
	    validate_phone "$user_input" || { ui_msgbox "⚠️  Invalid phone number format!"; continue; }
	    ;;
	  4)
	    validate_email "$user_input" || { ui_msgbox "⚠️  Invalid email format!"; continue; }
	    ;;
	  5)
	    validate_location "$user_input" || { ui_msgbox "⚠️  Invalid location format!"; continue; }
	    ;;
	  8|9|12|14)
	    # Telegram, X, TikTok & You tube handle
	    # Ensures the '@' is removed from the user input if preswnt
	    user_input="${user_input#@}"

	    if [[ "$choice" -eq 9 ]]; then
	      # Telegram >> Detect phone number: starts with + or only digits (allow spaces, (), -)
	      tg_phone=false
	      if [[ "$user_input" =~ ^\+?[0-9][0-9\ \+\(\)-]*$ ]]; then
		tg_phone=true
		validate_phone "$user_input" || { ui_msgbox "⚠️ Invalid phone number!"; continue; }
		user_input=$(echo "$user_input" | tr -cd '0-9') # Digits only
	      fi
	    fi
	    ;;
	esac
	break
      done

      social_url="${base_urls[$idx]}${user_input}"
      [[ "$tg_phone" == true ]] && social_url="tg://resolve?phone=$user_input"
      folder="${platform}_${user_input//[^a-zA-Z0-9@]/_}"

      (
	enter_or_create "$folder" || return 1
	generate_qr "$social_url" "$platform" || return 1

	write_metadata platform user_input url

      ) || return 1
    fi

    ui_yesno "✅  QR for $platform saved successfully!\n\n➕  Add another one?" || break
  done
}

manage_social_profiles() {
  local initial_profile profile action

  initial_profile="$1"
  while true; do
    if [[ -n "$initial_profile" ]]; then
      profile="$initial_profile"
      initial_profile="" # Clear the variable so the menu appears on the next loop
    else
      profile=$(select_item_from_list "$SOCIAL_DIR" "subdirs" "👥 🧰  Social Profiles Managment" "🔘 Select a profile to manage:") || return 1
    fi

    [[ -z "$profile" ]] && return

    # Inside profile menu
    while true; do
      action=$(ui_menu "🧰  Manage Profile: $profile" "Select an action:" \
        1 "➕  Add New Platform" \
        2 "🔎  Show Existing Platforms" \
        3 "🌐  Generate Follow Me Page" \
        4 "🔄  Rename Profile" \
        5 "🚮  Delete Entire Profile" \
        6 "🧰  Platform managment (experimental)")
      [[ -z "$action" ]] && break

      case "$action" in
        1) add_new_platform "$profile" ;;
	2) show_platforms "$profile" ;;
	3) generate_follow_me_index "$profile" ;;
	4) rename_selected "$profile" && break;;
	5) delete_selected "$profile" && break;;
	6) manage_social_platforms "$profile" ;;
      esac
    done
  done
}

add_new_profile() {
  name=$(get_unique_name "Social")
  (
    enter_or_create "$name" || return 1
    ui_msgbox "✅  Profile Created!"
  )

  manage_social_profiles "$name"
}

social_options=(
  [1]="➕  Add New Social Profile"
  [2]="🧰  Manage Social Profiles List"
)

social_actions=(
  [1]=add_new_profile
  [2]=manage_social_profiles
)

#################################

validate_pdf() {
  local strict=false
  local file

  # Parse arguments
  if [[ "$1" == "--strict" ]]; then
    strict=true
    shift
  fi
  file="$1"

  # 1. Must exist and be a regular file
  [[ ! -f "$file" ]] && return 1

  # 2. Must be a PDF by MIME type
  if ! file --mime-type "$file" | grep -q 'application/pdf'; then
    return 2
  fi

  # 3. If strict mode is on, run pdfinfo (if available)
  if [[ $strict == true ]]; then
    if ! command -v pdfinfo >/dev/null 2>&1; then
      return 3  # pdfinfo not installed
    fi
    if ! pdfinfo "$file" >/dev/null 2>&1; then
      return 4  # Corrupted or unreadable
    fi
  fi

  return 0
}

pdf_multi_server() {
  local pdf_file="$1"

  is_exist -f "$pdf_file" || return 1

  local pdf_servers="$PDF_DIR/servers"
  local pdf_servers_count=10
  local pdf_start_port=8081

  local current_dir current_port server_info_file

  for i in $(seq 1 "$pdf_servers_count"); do
    current_dir="$pdf_servers/$i"
    current_port=$((pdf_start_port + i - 1))
    server_info_file="$current_dir/$SERVER_INFO_FILE"

    local server_running=false
    local tunnel_running=false
    local found_slot=false

    # Create or enter directory
    enter_or_create "$current_dir" || continue

    if [[ -f "$server_info_file" ]]; then
      if ! source_if_safe "$server_info_file"; then
	echo "⚠️  Unsafe server info file: $server_info_file"
	continue
      fi
      # Check server & tunnel
      [[ -n "$spid" && "$spid" =~ ^[0-9]+$ ]] && ps -p "$spid" > /dev/null 2>&1 && server_running=true
      [[ -n "$tpid" && "$tpid" =~ ^[0-9]+$ ]] && ps -p "$tpid" > /dev/null 2>&1 && tunnel_running=true

      if [[ "$server_running" == true ]]; then
	echo "🔴  Slot $i (Port $current_port) server running. Skipping."
	continue
      fi

      if [[ "$tunnel_running" == true ]]; then
	echo "🛑  Killing orphaned tunnel in slot $i (PID: $tpid)..."
	kill_pid "$tpid" "Orphan Tunnel" || continue
	# Proceed to clean and use slot after killing tunnel
      fi

      if ! test_port "$current_port"; then
	echo "❌  Slot $i (Port $current_port) port is blocked. Skipping."
	continue
      fi
    fi
    # Clean slot files and break loop
    check_and_clean || continue
    found_slot=true
    echo "🟢  Slot $i is available"
    break
  done

  if [[ "$found_slot" != true ]]; then
    echo "❌  All $pdf_servers_count slots in use."
    echo "🛑  Stop a server via 'Utility Menu >> Manage Active Servers'"
    sleep 2
    return 1
  fi

  echo "📂  Target server dir: $current_dir"
  echo "🎯  Target port: $current_port"

  if ! cp "$pdf_file" "$current_dir/"; then
    echo "❌  Failed to copy $pdf_file to $current_dir"
    return 1
  fi

  local pdf_server_file=$(basename "$pdf_file")

  if [[ "$NEW_PDF" == true ]]; then
    echo "💾  Storing $pdf_server_file for future reuse..."
    cp -u "$pdf_file" "$PDF_STORE/"
  fi

  # Start the server with new pdf and port
  start_server "$pdf_server_file" "$current_port" || return 1
}

share_pdf() {
  # File selection
  local pdf_file="$1"

  while true; do
    NEW_PDF=false
    # If no file argument, launch selection UI
    if [[ -z "$pdf_file" ]]; then
      NEW_PDF=true
      if command -v nnn >/dev/null 2>&1; then
	pdf_file=$(launch_nnn) || return 1
      else
        pdf_file=$(ui_fselect "🔘 📁  Select PDF file to Serve" "$BASE_DIR") || return 1
      fi
    fi

    # Validate file
    validate_pdf --strict "$pdf_file"
    local rc=$?
    case "$rc" in
      0)
	ui_msgbox "✅  Valid PDF:\n📄  $pdf_file"
 	break
	;;
      1)
        ui_msgbox "❌  No file selected. Exiting"
	return 1
	;;
      2)
	ui_msgbox "❌  Not a valid PDF file:\n📄  $pdf_file"
	pdf_file=""
	continue   # reselect
	;;
      3)
	ui_yesno "⚠️  'pdfinfo' tool not installed.\n\n📄  $pdf_file\n\nProceed without strict validation?" || {
	  pdf_file=""
	  continue
	}
	;;
      4)
	ui_yesno "⚠️  File seems corrupted or unreadable:\n\n📄  $pdf_file\n\nProceed anyway?" || {
	  pdf_file=""
	  continue
	}
	;;
    esac
  done

  pdf_multi_server "$pdf_file" || return 1
}

manage_pdf_store() {
  local pdf_file action

  while true; do
    enter_or_create "$PDF_STORE"
    pdf_file=$(select_item_from_list "$PDF_STORE" "subfiles" "📚  PDF Manager" "🔘  Select a PDF file to manage:" "*.pdf")
    [[ -z "$pdf_file" ]] && return

    while true; do
      action=$(ui_menu "📄  $pdf_file" "🔘  Choose Action:" \
        1 "📤  Share PDF" \
        2 "📖  View PDF" \
        3 "📝  Rename PDF" \
        4 "🚮  Delete PDF")

      [[ -z "$action" ]] && return
      case "$action" in
	1) share_pdf "$PDF_STORE/$pdf_file" ;;
	2) xdg-open "$pdf_file" >/dev/null 2>&1 ;;
	3) rename_selected "PDF" "$pdf_file" && break ;;
        4) delete_selected "$pdf_file" && break ;;
      esac
    done
  done
}

list_valid_pdf() {
  local dir="$1"

  is_exist -d "$dir" || return 1

  # Collect valid .pdf files into an array
  valid_pdfs=()
  corrupt_pdfs=()
  while IFS= read -r -d '' f; do
    if validate_pdf "$f"; then
      valid_pdfs+=("$f")
    else
      corrupt_pdfs+=("$f") # optional: log or count invalid files
    fi
  done < <(find "$dir" -type f -iname '*.pdf' -print0)

  # Check if any valid PDFs were found
  if [[ ${#valid_pdfs[@]} -eq 0 ]]; then
    ui_msgbox "❌  No valid PDF documents found in $dir"
    return 1
  fi
  return 0
}

share_all_pdf_store() {
  local total_size pdf filename last_dir
  local short_path encoded_url size modified subdir

  list_valid_pdf "$PDF_STORE" || return 1

  if ! check_and_clean ; then
    ui_msgbox "❌  Failed directory check"
    return 1
  fi

  # Compute total size
  total_size=$(du -ch "${valid_pdfs[@]}" | awk '/total/{print $1}')

  # HTML Header with styles + download button
  cat > index.html <<EOF
<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0"/>
  <title>📚 PDF Library</title>
  <style>
    body {
      font-family: system-ui, sans-serif;
      background: #f7f9fc;
      color: #333;
      margin: 0;
      padding: 2rem;
    }
    h1 {
      text-align: center;
      font-size: 2rem;
      color: #444;
    }
    .summary {
      text-align: center;
      font-size: 1rem;
      margin-top: -1rem;
      margin-bottom: 2rem;
      color: #666;
    }
    .download-all {
      display: block;
      margin: 1rem auto;
      padding: 0.6rem 1.2rem;
      font-size: 1rem;
      background-color: #0077cc;
      color: white;
      border: none;
      border-radius: 5px;
      cursor: pointer;
    }
    .download-all:hover {
      background-color: #005fa3;
    }
    ul {
      max-width: 700px;
      margin: 2rem auto;
      padding: 0;
      list-style: none;
    }
    li {
      background: #fff;
      margin: 0.5rem 0;
      padding: 1rem;
      border-radius: 8px;
      box-shadow: 0 2px 4px rgba(0,0,0,0.05);
      display: flex;
      flex-direction: column;
      gap: 0.5rem;
    }
    a {
      text-decoration: none;
      color: #0077cc;
      font-weight: 500;
      font-size: 1.1rem;
    }
    a:hover {
      text-decoration: underline;
    }
    iframe {
      width: 100%;
      height: 300px;
      border: 1px solid #ddd;
      border-radius: 6px;
    }
  </style>
</head>
<body>
  <h1>📚 PDF Library</h1>
  <div class="summary">📦 Total size: $total_size</div>
  <button class="download-all" onclick="downloadAll()">📥 Download All</button>

  <script>
    function downloadAll() {
      const links = document.querySelectorAll("a[target='_blank']");
      links.forEach((link, i) => {
        setTimeout(() => {
          const a = document.createElement('a');
          a.href = link.href;
          a.download = '';
          document.body.appendChild(a);
          a.click();
          document.body.removeChild(a);
        }, i * 500); // delay between downloads
      });
    }
  </script>

  <ul>
EOF

  # Loop through each valid PDF
  for pdf in "${valid_pdfs[@]}"; do
    filename=$(basename "$pdf")
    last_dir=$(basename "$(dirname "$pdf")")
    short_path="$last_dir/$filename"

    # URL-encode the short path
    encoded_url=$(urlencode "$short_path")

    size=$(du -h "$pdf" | cut -f1)
    modified=$(date -r "$pdf" "+%Y-%m-%d %H:%M")
    subdir="$last_dir"
    [[ "$subdir" == "." ]] && subdir="(root)"

    cat >> index.html <<EOF
    <li>
      <div><strong>📘 <a href="$encoded_url" target="_blank">$filename</a></strong></div>
      <small>📁 $subdir &nbsp;&nbsp; 🕒 $modified &nbsp;&nbsp; 📦 $size</small>
      <iframe src="$encoded_url"></iframe>
    </li>
EOF

  done

  # HTML Footer
  cat >> index.html <<'EOF'
  </ul>
</body>
</html>
EOF

  echo "✅  index.html generated with PDF previews and download-all button."
  start_server || return 1
}

dynamic_pdf_server() {
  local choice dir

  # Use argument if valid directory
  if [[ -n "$1" && -d "$1" ]]; then
    dir="$1"
  else
    ui_msgbox "\
    📚  Welcome to the Dynamic PDF Library Server!

    This is a custom server that lets you host and browse your PDF files in a dynamic library.

    ✨ Features:
       🔄  Changes in the server directory are reflected immediately.
       🔒  Optional password protection for security.
       📤  Optional upload feature to add new PDFs directly via the server.
       📁  You can serve PDFs from previously shared ones in PDF Store or choose any custom folder.
       📄  Only valid PDF files inside the chosen folder will be served.
       ✅  Only valid PDF files could be uploaded.
       🚀  Launch your dynamic PDF library and access it from any device instantly!

    👣  Next, select which PDF library to serve:" "🌀  Dynamic PDF Server"

    choice=$(ui_menu "📚  PDF Library Source" "🔘 Select PDF library source folder:" \
      1 "💾  PDF Store (previously shared pdf files)" \
      2 "📂  Custom Folder (choose your own)")

    case "$choice" in
      1) dir="$PDF_STORE" ;;
      2) dir="$(serve_custom 'pdf')" ;;
    esac
  fi

  is_exist -d "$dir" || return 1

  ui_msgbox "📚  Serving dynamic PDF library from:\n📂  $dir"

  enter_or_create "$dir"

  if ! check_and_clean ; then
    ui_msgbox "❌  Failed directory check"
    return 1
  fi

  list_valid_pdf "$dir" || return 1

  cat << 'EOF' > "$PYTHON_PDF_SCRIPT" && chmod +x "$PYTHON_PDF_SCRIPT"
#!/usr/bin/env bash
# QRMe Dynamic PDF Server — busybox httpd + bash CGI (no Python).
# Simplified vs. the legacy Python server:
#   KEPT:    HTML listing, PDF iframe preview, optional basic-auth password,
#            "Download All" button, QR image, live dir reflection via CGI.
#   DROPPED: File upload, ZIP-bundle download (busybox CGI cannot parse
#            multipart/form-data or JSON POST bodies in pure bash reliably).
set -u

PORT="${1:-8000}"
SERVER_DIR="${2:-$PWD}"
PASSWORD="${3:-}"
UPLOAD_FLAG="${4:-false}"

[ -d "$SERVER_DIR" ] || { echo "Error: directory '$SERVER_DIR' does not exist." >&2; exit 1; }
cd "$SERVER_DIR" || exit 1

# ── httpd.conf ──────────────────────────────────────────────────────────────
{
  echo "I:index.html"
  echo "*.sh:/data/data/com.termux/files/usr/bin/bash"
  [ -n "$PASSWORD" ] && echo "/:user:$PASSWORD"
} > httpd.conf

# ── CGI script that renders the listing on every request ───────────────────
mkdir -p cgi-bin
cat > cgi-bin/index.sh <<'CGI_EOF'
#!/usr/bin/env bash
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT" || exit 1

urlencode() {
  local LC_ALL=C s="$1" out="" i c
  for ((i=0; i<${#s}; i++)); do
    c="${s:i:1}"
    case "$c" in
      [a-zA-Z0-9._~/-]) out+="$c" ;;
      *) printf -v c '%%%02X' "'$c"; out+="$c" ;;
    esac
  done
  printf '%s' "$out"
}

human() {
  local b=$1
  if   (( b < 1024 ));            then printf '%d B'   "$b"
  elif (( b < 1048576 ));         then awk -v v="$b" 'BEGIN{printf "%.1f KB", v/1024}'
  elif (( b < 1073741824 ));      then awk -v v="$b" 'BEGIN{printf "%.1f MB", v/1048576}'
  else                                 awk -v v="$b" 'BEGIN{printf "%.1f GB", v/1073741824}'
  fi
}

EXCLUDE='port.slot server.pid tunnel.pid server.log cloud.log serverdir.png'
mapfile -d '' -t pdfs < <(find . -type f -iname '*.pdf' -print0 2>/dev/null | sort -z)

total=0
sizes=()
for p in "${pdfs[@]}"; do
  sz=$(stat -c %s "$p" 2>/dev/null)
  sizes+=("$sz")
  total=$((total + sz))
done

printf 'Content-Type: text/html; charset=utf-8\r\n\r\n'
cat <<HTMLHEAD
<!DOCTYPE html>
<html lang="en"><head><meta charset="UTF-8"/>
<meta name="viewport" content="width=device-width,initial-scale=1"/>
<title>📚 PDF Library</title>
<style>
 body{font-family:system-ui,sans-serif;background:#f7f9fc;color:#333;margin:0;padding:2rem}
 h1{text-align:center;font-size:2rem;color:#444}
 .summary{text-align:center;color:#666;margin-bottom:2rem}
 .qr-code{text-align:center;margin:1rem auto;padding:1rem;background:#fff;border-radius:8px;box-shadow:0 2px 4px rgba(0,0,0,.05);max-width:200px}
 .qr-code img{max-width:100%;height:auto}
 .actions{text-align:center;margin:1rem auto;max-width:700px}
 button{padding:.6rem 1.2rem;background:#0077cc;color:#fff;border:none;border-radius:5px;cursor:pointer;font-size:1rem}
 button:hover{background:#005fa3}
 ul{max-width:700px;margin:2rem auto;padding:0;list-style:none}
 li{background:#fff;margin:.5rem 0;padding:1rem;border-radius:8px;box-shadow:0 2px 4px rgba(0,0,0,.05);display:flex;flex-direction:column;gap:.5rem}
 li a{color:#0077cc;text-decoration:none;font-weight:500;font-size:1.1rem}
 li a:hover{text-decoration:underline}
 .preview{display:none;width:100%;height:320px;border:1px solid #ddd;border-radius:6px;margin-top:.3rem}
 .row-actions{display:flex;gap:.5rem;flex-wrap:wrap;margin-top:.3rem}
 .row-actions button{padding:.3rem .7rem;font-size:.9rem}
 small{color:#666}
</style>
<script>
function downloadAll(){
 const links=document.querySelectorAll('a.pdflink');
 links.forEach((a,i)=>setTimeout(()=>{
  const x=document.createElement('a');x.href=a.href;x.download='';
  document.body.appendChild(x);x.click();document.body.removeChild(x);
 },i*500));
}
function togglePreview(btn){
 const li=btn.closest('li'), frame=li.querySelector('iframe.preview');
 if(frame.style.display==='block'){ frame.removeAttribute('src'); frame.style.display='none'; btn.textContent='🔎 Preview'; }
 else { frame.src=frame.dataset.src; frame.style.display='block'; btn.textContent='❌ Close preview'; }
}
</script>
</head><body>
<h1>📚 PDF Library</h1>
HTMLHEAD

printf '<div class="summary">📦 %d PDFs · Total size: %s</div>\n' "${#pdfs[@]}" "$(human "$total")"

[ -f serverdir.png ] && printf '<div class="qr-code"><h3>Scan to Access</h3><img src="/serverdir.png" alt="Server QR"></div>\n'

printf '<div class="actions"><button onclick="downloadAll()">⬇️ Download All</button></div>\n<ul>\n'

for i in "${!pdfs[@]}"; do
  p="${pdfs[i]#./}"; name="${p##*/}"
  skip=0; for x in $EXCLUDE; do [ "$name" = "$x" ] && skip=1 && break; done
  (( skip )) && continue
  enc=$(urlencode "$p")
  mt=$(date -r "./$p" '+%Y-%m-%d %H:%M' 2>/dev/null)
  sub="$(dirname "$p")"; [ "$sub" = "." ] && sub="(root)"
  printf '  <li>\n    <div><strong>📘 <a class="pdflink" href="/%s" target="_blank">%s</a></strong></div>\n' "$enc" "$name"
  printf '    <small>📁 %s &nbsp;&nbsp; 🕒 %s &nbsp;&nbsp; 📦 %s</small>\n' "$sub" "$mt" "$(human "${sizes[i]}")"
  printf '    <div class="row-actions"><button onclick="togglePreview(this)">🔎 Preview</button></div>\n'
  printf '    <iframe class="preview" data-src="/%s" loading="lazy"></iframe>\n  </li>\n' "$enc"
done
printf '</ul></body></html>\n'
CGI_EOF
chmod +x cgi-bin/index.sh

# ── Root index redirects to CGI so live regeneration works ──────────────────
cat > index.html <<'REDIR'
<!DOCTYPE html><html><head>
<meta http-equiv="refresh" content="0;url=/cgi-bin/index.sh">
<title>📚 PDF Library</title></head>
<body><p>Loading PDF library… <a href="/cgi-bin/index.sh">continue</a></p></body></html>
REDIR

# ── Announce & hand off to busybox httpd ───────────────────────────────────
echo "📚 Serving PDFs from $SERVER_DIR on port $PORT" >&2
if [ -n "$PASSWORD" ]; then echo "🔒 Password protection enabled." >&2
else                        echo "🚫 Password protection disabled." >&2; fi
if [ "$UPLOAD_FLAG" = "true" ]; then
  echo "⚠️  Upload feature is not supported by the busybox-based server." >&2
fi

exec busybox httpd -f -v -p "0.0.0.0:$PORT" -h "$SERVER_DIR" -c "$SERVER_DIR/httpd.conf"
EOF

  echo "🧰  Dynamic PDF server launcher (busybox) created!"
  start_server --dynamic-pdf || return 1
}

pdf_options=(
  [1]="➕  Share New PDF"
  [2]="🧰  Manage Existing PDFs"
  [3]="📚  Share ALL PDFs in Store"
  [4]="🌀  Launch Dynamic pdf server"
)

pdf_actions=(
  [1]=share_pdf
  [2]=manage_pdf_store
  [3]=share_all_pdf_store
  [4]=dynamic_pdf_server
)

#################################
human_readable_size() {
  local bytes=$1
  local kib=1024
  local mib=$((kib*kib))
  local gib=$((kib*kib*kib))
  local tib=$((kib*kib*kib*kib))

  if (( bytes >= tib )); then
    printf "%.2f TiB" "$(bc -l <<< "$bytes/$tib")"
  elif (( bytes >= gib )); then
    printf "%.2f GiB" "$(bc -l <<< "$bytes/$gib")"
  elif (( bytes >= mib )); then
    printf "%.2f MiB" "$(bc -l <<< "$bytes/$mib")"
  elif (( bytes >= kib )); then
    printf "%.2f KiB" "$(bc -l <<< "$bytes/$kib")"
  else
    printf "%d B" "$bytes"
  fi
}

calculate_dir_size() {
  local dir="${1:-.}"
  local total_bytes=0
  local file

  while IFS= read -r -d '' file; do
    ((total_bytes += $(stat -c "%s" "$file" 2>/dev/null || echo 0)))
  done < <(find "$dir" -type f -print0)

  local size_human
  size_human=$(human_readable_size "$total_bytes")
  echo "$total_bytes:$size_human"
}

generate_html() {
  local mode="$1"       # "list" or "gallery"
  local base_dir="$2"
  local prefix="$3"
  local depth="${4:-0}"
  MAX_DEPTH="${MAX_DEPTH:-20}"

  if (( depth > MAX_DEPTH )); then
    if [[ "$mode" == "list" ]]; then
      echo "<li><span class=\"icon\">❗️</span> <em>Max depth reached</em></li>"
    else
      echo "<p><span class=\"icon\">❗️</span> <em>Max depth reached</em></p>"
    fi
    return
  fi

  # Wrapper tags for root level
  if (( depth == 0 )); then
    if [[ "$mode" == "list" ]]; then
      echo '<ul id="fileList">'
    else
      echo '<div class="gallery-grid">'
    fi
  else
    if [[ "$mode" == "list" ]]; then
      echo '<ul>'
    else
      echo '<div style="padding-left:1.5em;">'
    fi
  fi

  # Process directories first
  find "$base_dir" -mindepth 1 -maxdepth 1 -type d | sort | while read -r dir; do
    local name=$(basename "$dir")
    local rel="${prefix}${name}/"

    if [[ "$mode" == "list" ]]; then
      echo "<li data-name=\"${name,,}\" data-size=\"0\" data-type=\"folder\"><details>"
      echo "<summary><input type=\"checkbox\" class=\"folder-check\"> <span class=\"icon\">📁</span> $name</summary>"
      generate_html "$mode" "$dir" "$rel" $((depth + 1))
      echo "</details></li>"
    else
      echo "<details class=\"gallery-folder\" data-name=\"${name,,}\" data-size=\"0\" data-type=\"folder\">"
      echo "<summary><input type=\"checkbox\" class=\"folder-check\"> <span class=\"icon\">📁</span> $name</summary>"
      echo "<div class=\"gallery-folder-contents\">"
      generate_html "$mode" "$dir" "$rel" $((depth + 1))
      echo "</div></details>"
    fi
  done

  # Process files
  local name lc type icon size rel
  find "$base_dir" -mindepth 1 -maxdepth 1 -type f | sort | while read -r file; do
    name=$(basename "$file")
    lc="${name,,}"
    type="${lc##*.}"
    icon="❓"

    case "$lc" in
      *.jpg|*.jpeg|*.png|*.gif|*.webp|*.svg) icon="📷" ;;
      *.mp4|*.mkv|*.webm|*.mov|*.avi)        icon="🎥" ;;
      *.mp3|*.ogg|*.wav|*.flac)              icon="🎧" ;;
      *.pdf)                                 icon="📄" ;;
      *.doc|*.docx|*.odt|*.txt|*.md|*.log)   icon="📝" ;;
      *.xls|*.xlsx|*.ods)                    icon="📊" ;;
      *.ppt|*.pptx|*.odp)                    icon="📽️" ;;
      *.json|*.yaml|*.yml)                   icon="🧾" ;;
      *.vcf)                                 icon="📇" ;;
      *.zip|*.tar|*.gz|*.xz|*.7z|*.rar)      icon="📦" ;;
      *.sh|*.bash|*.js|*.ts|*.css|*.c)       icon="💻" ;;
      *.cpp|*.h|*.java|*.py|*.rs|*.go)       icon="💻" ;;
      *.html|*.htm|*.xml)                    icon="🌐" ;;
    esac

    size=$(stat -c%s "$file" 2>/dev/null || echo 0)
    rel="${prefix}${name}"

    if [[ "$mode" == "list" ]]; then
      echo "<li data-name=\"${name,,}\" data-size=\"$size\" data-type=\"$type\">"
      echo "<input type=\"checkbox\" class=\"file-check\" data-path=\"$rel\">"
      echo "<span class=\"icon\">$icon</span> <a href=\"$rel\" target=\"_blank\">$name</a>"
      echo "<span class=\"size\">($(human_readable_size $size))</span></li>"
    else
      # gallery mode with previews
      echo "<div class=\"gallery-item\" data-name=\"${name,,}\" data-size=\"$size\" data-type=\"$type\">"
      echo "<input type=\"checkbox\" class=\"file-check\" data-path=\"$rel\">"

      case "$lc" in
	*.jpg|*.jpeg|*.png|*.gif|*.webp|*.svg)
	  echo "<img src=\"$rel\" alt=\"$name\" loading=\"lazy\" style=\"max-width:100%; height:auto; border-radius:6px;\" />"
	  echo "<div><a href=\"$rel\" target=\"_blank\">$name</a></div>"
	  ;;
	*.mp4|*.mkv|*.webm|*.mov|*.avi)
	  echo "<video controls preload=\"metadata\" style=\"max-width:100%; max-height:200px; border-radius:6px;\">"
 	  echo "<source src=\"$rel\" type=\"video/${type}\">"
	  echo "Your browser does not support the video tag."
	  echo "</video>"
	  echo "<div><a href=\"$rel\" target=\"_blank\">$name</a></div>"
	  ;;
	*.mp3|*.ogg|*.wav|*.flac)
	  echo "<audio controls style=\"width: 100%;\">"
	  echo "<source src=\"$rel\" type=\"audio/${type}\">"
	  echo "Your browser does not support the audio element."
	  echo "</audio>"
	  echo "<div><a href=\"$rel\" target=\"_blank\">$name</a></div>"
	  ;;
	*.pdf)
	  echo "<embed src=\"$rel\" type=\"application/pdf\" width=\"100%\" height=\"300px\" style=\"border-radius:6px;\" />"
	  echo "<div><a href=\"$rel\" target=\"_blank\">$name</a></div>"
	  ;;
	*)
	  echo "<a href=\"$rel\" target=\"_blank\"><span class=\"icon\">$icon</span> $name</a>"
	  ;;
      esac

      echo "<span class=\"size\">($(human_readable_size $size))</span>"
      echo "</div>"
    fi
  done

  # Close wrappers
  [[ "$mode" == "list" ]] && echo '</ul>'

  [[ "$mode" == "gallery" ]] && echo '</div>'
}

generate_smart_index() {
  local dir="${1:-$(pwd)}"

  echo "📄  Generating smart files list with search, sort, icons and gallery mode"

  {
    cat <<'EOF'
<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8" />
  <title>📁 Files</title>
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <style>
    body { font-family: sans-serif; padding: 1.5em; background: #f9f9f9; color: #333; }
    h2 { font-size: 1.4em; margin-bottom: 0.5em; }
    .controls { margin-bottom: 1em; display: flex; flex-wrap: wrap; align-items: center; gap: 1em; }
    input[type="text"] { flex-grow: 1; padding: 0.5em; font-size: 1em; border: 1px solid #ccc; border-radius: 4px; }
    ul { list-style: none; padding-left: 1em; }
    li { margin-bottom: 0.4em; }
    a { text-decoration: none; color: #0077cc; font-weight: bold; }
    .icon { margin-right: 0.5em; }
    .size { color: #888; font-size: 0.9em; margin-left: 0.5em; }
    summary { cursor: pointer; }
    .hidden { display: none; }
    .gallery-grid { display: grid; grid-template-columns: repeat(auto-fill, minmax(200px, 1fr)); gap: 1em; }
    .gallery-item { text-align: center; border: 1px solid #ccc; padding: 0.5em; border-radius: 8px; }
    .gallery-item img, .gallery-item video { max-width: 100%; height: auto; display: block; margin: 0 auto 0.5em; }
    .document-item { text-align: left; }
    .breadcrumb { margin-bottom: 1em; }
    .qr-box { background: #e8f5e9; border: 2px solid #4caf50; padding: 1em; margin-bottom: 1.5em; border-radius: 8px; text-align: center; }
    .qr-box p { margin: 0.5em 0; color: #388e3c; font-weight: bold; }

    /* Gallery folder */
    details.gallery-folder summary {
      cursor: pointer;
      user-select: none;
      font-weight: bold;
    }
    details.gallery-folder input.folder-check {
      margin-right: 0.5em;
      vertical-align: middle;
    }

    /* Gallery item style */
    .gallery-item {
      border: 1px solid #ccc;
      border-radius: 8px;
      padding: 0.5em;
      width: 200px;
      box-sizing: border-box;
      display: flex;
      flex-direction: column;
      align-items: flex-start;
      gap: 0.3em;
    }
    .gallery-item .icon {
      font-size: 1.5em;
      margin-right: 0.3em;
      vertical-align: middle;
    }
    .gallery-item input.file-check {
      margin-bottom: 0.3em;
    }

    @media (prefers-color-scheme: dark) {
      body { background: #1e1e1e; color: #ccc; }
      a { color: #89ddff; }
      input[type="text"] { background: #2a2a2a; color: #ddd; border: 1px solid #555; }
      .size { color: #aaa; }
      .gallery-item { background: #2a2a2a; border: 1px solid #555; }
      .qr-box { background: #333; border: 2px solid #66bb6a; color: #e8f5e9; }
    }
  </style>
  <script>
    // Format bytes for display
    function formatBytes(bytes) {
      if (bytes < 1024) return bytes + " B";
      if (bytes < 1048576) return (bytes / 1024).toFixed(1) + " KB";
      if (bytes < 1073741824) return (bytes / 1048576).toFixed(1) + " MB";
      return (bytes / 1073741824).toFixed(1) + " GB";
    }

    // Filter list by search input
    function filterList() {
      const input = document.getElementById("searchBox").value.toLowerCase();
      const items = document.querySelectorAll("#fileList > li[data-name]");
      items.forEach(item => {
        const anchor = item.querySelector("a");
        if (!anchor) return;
        const filename = anchor.textContent.toLowerCase();
        const match = filename.includes(input);
        item.style.display = match ? "" : "none";
        if (match && input.length > 0) {
          const rawText = anchor.textContent;
          const regex = new RegExp(`(${input})`, "gi");
          anchor.innerHTML = rawText.replace(regex, "<mark>$1</mark>");
        } else {
          anchor.innerHTML = anchor.textContent;
        }
      });
    }

    // Toggle between list and gallery views
    function toggleView() {
      const list = document.getElementById("listView");
      const gallery = document.getElementById("galleryView");
      const button = document.getElementById("toggleViewBtn");
      if (list.classList.contains("hidden")) {
        list.classList.remove("hidden");
        gallery.classList.add("hidden");
        button.textContent = "🖼️ Gallery View";
      } else {
        list.classList.add("hidden");
        gallery.classList.remove("hidden");
        button.textContent = "📋 List View";
      }
      updateFileStats();
    }

    // Update file selection stats in both views (sync both counters)
    function updateFileStats() {
      const listItems = Array.from(document.querySelectorAll("#fileList > li[data-size]"));
      const galleryItems = Array.from(document.querySelectorAll("#galleryView .gallery-item, #galleryView details.gallery-folder"));

      const allItems = listItems.concat(galleryItems);

      // Use a Set to avoid counting duplicates when files appear in multiple selected folders
      const selectedFiles = new Set();

      allItems.forEach(item => {
          const cb = item.querySelector("input.file-check, input.folder-check");
          if (cb && cb.checked) {
              if (item.classList.contains("gallery-folder") || item.dataset.type === "folder") {
                  // For folders, recursively gather all descendant files
                  const descendantFiles = item.querySelectorAll("input.file-check");
                  descendantFiles.forEach(fileCb => {
                      const fileItem = fileCb.closest("[data-size]");
                      if (fileItem) selectedFiles.add(fileItem);
                  });
              } else {
                  // Single file item
                  selectedFiles.add(item);
              }
          }
      });

      let totalSize = 0;
      selectedFiles.forEach(item => {
          const size = parseInt(item.dataset.size);
          if (!isNaN(size)) totalSize += size;
      });

      const stats = `📦 Selected: ${selectedFiles.size} of ${allItems.length} files — Total size: ${formatBytes(totalSize)}`;

      // Update both counters so either view shows current stats
      ["fileStats", "fileStatsGallery"].forEach(id => {
          const el = document.getElementById(id);
          if (el) el.textContent = stats;
      });
    }

    // Toggle select/unselect all checkboxes in both views
    function toggleSelect() {
      const checkboxes = document.querySelectorAll(".file-check, .folder-check");
      const allChecked = Array.from(checkboxes).every(cb => cb.checked);
      const newState = !allChecked;
      checkboxes.forEach(cb => (cb.checked = newState));
      // update all toggle buttons' label
      document.querySelectorAll(".toggle-select-btn").forEach(btn => {
        btn.textContent = newState ? "❌ Unselect All" : "✅ Select All";
      });
      updateFileStats();
    }

    // Download all selected files (including files inside checked folders)
    function downloadSelected() {
        const selectedFiles = new Set();

        // Find all checked file checkboxes
        document.querySelectorAll(".file-check:checked").forEach(cb => {
            const fileItem = cb.closest("[data-path]");
            if (fileItem) selectedFiles.add(fileItem.dataset.path);
        });

        // Find all checked folders and include their descendant files
        document.querySelectorAll(".folder-check:checked").forEach(cb => {
            const folder = cb.closest("details");
            if (folder) {
                folder.querySelectorAll(".file-check").forEach(fileCb => {
                    const fileItem = fileCb.closest("[data-path]");
                    if (fileItem) selectedFiles.add(fileItem.dataset.path);
                });
            }
        });

        if (selectedFiles.size === 0) {
            alert("Please select at least one file to download.");
            return;
        }

        // Download each file
        selectedFiles.forEach(path => {
            const link = document.createElement("a");
            link.href = path;
            link.download = "";
            document.body.appendChild(link);
            link.click();
            document.body.removeChild(link);
        });
    }

    // Update parent checkboxes based on children selections
    function updateParentCheckboxes(childCheckbox) {
      const details = childCheckbox.closest("details");
      if (!details) return;

      const allChildren = details.querySelectorAll("input[type='checkbox']");
      const checkedChildren = details.querySelectorAll("input[type='checkbox']:checked");

      const parentCheckbox = details.querySelector(".folder-check");
      if (parentCheckbox) {
        parentCheckbox.checked = allChildren.length > 0 && allChildren.length === checkedChildren.length;
        if (parentCheckbox.checked) {
          parentCheckbox.indeterminate = false;
        } else if (checkedChildren.length > 0) {
          parentCheckbox.indeterminate = true;
        } else {
          parentCheckbox.indeterminate = false;
        }
      }

      const parentDetails = details.closest("details");
      if (parentDetails) {
        updateParentCheckboxes(parentDetails.querySelector("input[type='checkbox']"));
      }
    }

    // Sort the list view only (li elements inside #fileList)
    let currentSort = { criterion: null, ascending: true };
    function sortList(criterion, button) {
      const list = document.getElementById("fileList");
      const items = Array.from(list.querySelectorAll("li[data-" + criterion + "]"));

      if (currentSort.criterion === criterion) {
        currentSort.ascending = !currentSort.ascending;
      } else {
        currentSort = { criterion: criterion, ascending: true };
      }

      items.sort((a, b) => {
        let va = a.dataset[criterion];
        let vb = b.dataset[criterion];
        if (criterion === "size") {
          va = parseInt(va);
          vb = parseInt(vb);
        } else {
          va = va.toLowerCase();
          vb = vb.toLowerCase();
        }
        const cmp = va < vb ? -1 : va > vb ? 1 : 0;
        return currentSort.ascending ? cmp : -cmp;
      });

      items.forEach(item => list.appendChild(item));

      document.querySelectorAll('button[onclick^="sortList"]').forEach(btn => {
        btn.textContent = btn.textContent.replace(/[↑↓]/g, "");
      });
      button.textContent += currentSort.ascending ? " ↑" : " ↓";
    }

    document.addEventListener("DOMContentLoaded", () => {
      // Checkbox event listeners (for both list and gallery)
      document.querySelectorAll(".file-check").forEach(cb => {
        cb.addEventListener("change", function () {
          updateFileStats();
          updateParentCheckboxes(this);
        });
      });
      document.querySelectorAll(".folder-check").forEach(cb => {
        cb.addEventListener("change", function () {
          const detailElement = this.closest("details");
          if (!detailElement) return;
          const childCheckboxes = detailElement.querySelectorAll("input[type='checkbox']");
          childCheckboxes.forEach(childCb => {
            childCb.checked = this.checked;
          });
          updateFileStats();
          updateParentCheckboxes(this);
        });
      });

      // Initialize toggle-select button labels to match initial state
      document.querySelectorAll(".toggle-select-btn").forEach(btn => {
        btn.textContent = "✅ Select All";
      });

      updateFileStats();
    });
  </script>
</head>
<body>
  <h2>📁 Files Available</h2>
  <div class="breadcrumb">
EOF
    # QR display
    local qr_file="$(basename "$dir").png"
    printf '<div class="qr-box">
      <p>📱 Scan this QR code to access the server from another device:</p>
      <img src="%s" alt="QR Code to access server" style="max-width: 200px;">
    </div>\n' "$qr_file"

    cat <<'EOF'
  <div class="controls">
    <input type="text" id="searchBox" oninput="filterList()" placeholder="🔍 Search files...">
    <button id="toggleViewBtn" onclick="toggleView()">🖼️ Gallery View</button>
  </div>

  <!-- LIST VIEW -->
  <div id="listView">
    <div style="margin-bottom: 1em; display: flex; gap: 1em; flex-wrap: wrap; align-items: center;">
      <div>
        🔃 Sort by:
          <button onclick="sortList('name', this)">Name</button>
          <button onclick="sortList('size', this)">Size</button>
          <button onclick="sortList('type', this)">Type</button>
      </div>
      <div style="margin-left: auto;">
        <button id="toggleSelectBtn" class="toggle-select-btn" onclick="toggleSelect()">✅ Select All</button>
        <button onclick="downloadSelected()">⬇️ Download Selected</button>
      </div>
    </div>
    <p id="fileStats"></p>
EOF

    generate_html "list" "." ""

    cat <<'EOF'
  </div>

  <!-- GALLERY VIEW (same select/download/stats controls) -->
  <div id="galleryView" class="hidden">
    <div style="margin-bottom: 1em; display: flex; gap: 1em; flex-wrap: wrap; align-items: center;">
      <div style="margin-left: auto;">
        <button class="toggle-select-btn" onclick="toggleSelect()">✅ Select All</button>
        <button onclick="downloadSelected()">⬇️ Download Selected</button>
      </div>
    </div>
    <p id="fileStatsGallery"></p>
EOF

    generate_html "gallery" "." ""

    cat <<'EOF'
  </div>
</body>
</html>
EOF
  } > "index.html"
}

smart_zip_update() {
  local dir="${1:-$PWD}"
  local zip_name="QRMe.zip"

  echo "🔜  Applying smart ZIP logic ..."

  # Gather all files in dir relative paths
  mapfile -t all_files < <(find "$dir" -type f -printf "%P\n")

  # Exclude the ZIP itself
  current_files=()
  for f in "${all_files[@]}"; do
    [[ "$f" == "$zip_name" ]] && continue
    current_files+=("$f")
  done

  if [ "${#current_files[@]}" -eq 0 ]; then
    if [ -f "$zip_name" ]; then
      echo "📦  Only $zip_name found"
      echo ">>  Skipping update to preserve existing archive."
      return 0
    else
      echo "❌  No files to zip and no existing archive found!"
      return 1
    fi
  fi

  if [ ! -f "$zip_name" ]; then
    echo "📦  Creating new ZIP..."
    if ! zip -r "$zip_name" "${current_files[@]}" >/dev/null; then
      echo "❌  Failed to create $zip_name"
      return 1
    fi
    echo "✅  New ZIP archive created."
  else
    echo "🔍  Updating existing ZIP..."
    mapfile -t zip_contents < <(zipinfo -1 "$zip_name")

    to_add=()
    for f in "${current_files[@]}"; do
      file_in_zip=false
      for zf in "${zip_contents[@]}"; do
        [[ "$zf" == "$f" ]] && file_in_zip=true && break
      done
      [[ $file_in_zip == false ]] && to_add+=("$f")
    done

    to_remove=()
    for zf in "${zip_contents[@]}"; do
      # Remove if it no longer exists
      [[ ! -f "$zf" ]] && [[ "$zf" != "$zip_name" ]] && to_remove+=("$zf")
    done

    if [ ${#to_add[@]} -eq 0 ] && [ ${#to_remove[@]} -eq 0 ]; then
      echo "✅  ZIP is already up to date."
    else
      [ ${#to_add[@]} -gt 0 ] && zip -ur "$zip_name" "${to_add[@]}" >/dev/null
      [ ${#to_remove[@]} -gt 0 ] && zip -d "$zip_name" "${to_remove[@]}" >/dev/null
      echo "✅  ZIP archive updated."
    fi
  fi
  return 0
}

generate_zip_index() {
  local dir="${1:-$PWD}"
  local zip_name="QRMe.zip"
  local zip_size zip_hash qr_file

  smart_zip_update || return 1

  echo "📦  Generating ZIP index..."

  zip_size=$(du -h "$zip_name" | cut -f1)
  zip_hash=$(sha256sum "$zip_name" | awk '{print $1}')
  qr_file="$(basename "$dir").png"

  cat <<EOF > index.html
<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <meta name="description" content="Download shared ZIP file securely and easily." />
  <title>📦 Shared Files</title>
  <style>
    body {
      font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif;
      background-color: #f4f6f8;
      margin: 0;
      padding: 1em;
      text-align: center;
    }
    h2 {
      color: #222;
      margin-top: 0.5em;
      font-size: clamp(1.5rem, 4vw, 2rem);
    }
    a.download-link {
      font-size: 1.2em;
      color: white;
      background: #0077cc;
      padding: 0.8em 1.5em;
      border-radius: 8px;
      display: inline-block;
      text-decoration: none;
      margin: 1em 0;
      box-shadow: 0 3px 6px rgba(0,0,0,0.1);
      transition: background 0.2s;
    }
    a.download-link:hover {
      background: #005fa3;
    }
    a.download-link .zip-name {
      font-weight: bold;
      font-size: 1.1em;
    }
    a.download-link .zip-size {
      font-size: 0.95em;
      opacity: 0.85;
    }
    code {
      background: #eee;
      padding: 2px 6px;
      border-radius: 4px;
      font-family: monospace;
      font-size: 0.9em;
    }
    .hash-box {
      background: white;
      border-radius: 8px;
      padding: 0.5em 1em;
      margin: 1em auto;
      display: inline-block;
      font-size: 0.9em;
      word-break: break-all;
      box-shadow: 0 2px 4px rgba(0,0,0,0.05);
    }
    .qr-box {
      margin: 2em auto;
      padding: 1em;
      background: white;
      border-radius: 12px;
      box-shadow: 0 2px 6px rgba(0,0,0,0.1);
      max-width: 250px;
    }
    .qr-box img {
      width: 100%;
      height: auto;
    }
    p.note {
      font-size: 0.9em;
      color: #555;
    }
  </style>
</head>
<body>
  <h2>📦 Download Shared ZIP</h2>
  <a href="$zip_name" download class="download-link">
    ⬇️  Download <span class="zip-name">$zip_name</span> <span class="zip-size">($zip_size)</span>
  </a>

  <div class="hash-box">
    🔒 SHA256: <code>$zip_hash</code>
  </div>

  <p class="note">📱 iPhone users: open the downloaded file in the <b>Files</b> app.</p>

  <div class="qr-box">
    <p>📷 Scan this QR code to rrwfrom another device:</p>
    <img src="$qr_file" alt="QR Code" />
  </div>
</body>
</html>
EOF

  echo "✅  ZIP index generated."
}

generate_smart_index_simple() {

  local base_dir="${1:-$PWD}"
  echo "🧠  Generating recursive smart gallery from: $base_dir"

  # Find all directories and process them one by one
  find "$base_dir" -type d | while read -r dir; do
    echo "📂  Processing directory: $dir"

    # Get the relative path from the base directory
    local rel_path="${dir#"$base_dir"}"
    # Use dirname to handle the root directory case
    local up_path=$(echo "$rel_path" | sed 's/[^/]\+/\.\./g')
    local up_one_level=$(echo "$rel_path" | sed 's/[^/]\+/\.\./g' | sed 's/\.\.\///')

    {
      printf '<!DOCTYPE html>\n<html><head><meta charset="utf-8">\n'
      printf '<title>Smart Gallery - %s</title>\n' "${dir##*/}"
      printf '<style>body { font-family: sans-serif; } img { max-width: 200px; margin: 10px; }</style>\n'
      printf '</head><body>\n'
      printf '<h2>🧠 Smart Gallery - %s</h2>\n' "${dir##*/}"

      # Breadcrumb navigation
      printf '<p>📂 <a href="%s/index.html">Home</a>' "${up_path}"
      local IFS='/'
      local path_segment=""
      local rel_link=""
      for part in $rel_path; do
        if [[ -n "$part" ]]; then
          rel_link="$rel_link../"
          printf ' / <a href="%sindex.html">%s</a>' "$rel_link" "$part"
        fi
      done
      printf '</p>\n'

      # Parent link if not at the root
      if [[ "$dir" != "$base_dir" ]]; then
        printf '<p><a href="../index.html">⬅️ Up one level</a></p>\n'
      fi

      # Folders
      printf '<h3>📁 Folders:</h3>\n<ul>\n'
      for sub in "$dir"/*/; do
        [ -d "$sub" ] && printf '<li><a href="%s/index.html">%s</a></li>\n' "$(basename "$sub")" "$(basename "$sub")"
      done
      printf '</ul>\n'

      # Images
      printf '<h3>📸 Images:</h3>\n'
      for img in "$dir"/*.{jpg,jpeg,png,gif,webp}; do
        [ -f "$img" ] && printf '<img src="%s" alt="%s">\n' "$(basename "$img")" "$(basename "$img")"
      done

      # Videos
      printf '<h3>🎥 Videos:</h3>\n'
      for vid in "$dir"/*.{mp4,webm,mov}; do
        [ -f "$vid" ] && {
          printf '<video controls width="320">\n'
          printf '<source src="%s">\n' "$(basename "$vid")"
          printf '</video>\n'
        }
      done

      # Audio
      printf '<h3>🎧 Audio:</h3>\n'
      for aud in "$dir"/*.{mp3,ogg,wav}; do
        [ -f "$aud" ] && {
          printf '<p><strong>🎵%s</strong></p>\n' "$(basename "$aud")"
          printf '<audio controls><source src="%s"></audio>\n' "$(basename "$aud")"
        }
      done

      # Documents
      printf '<h3>📄 Documents:</h3>\n'
      for doc in "$dir"/*.{pdf,doc,docx,ppt,pptx}; do
        [ -f "$doc" ] && {
          name="$(basename "$doc")"
          printf '<div style="margin: 10px 0;">\n<strong>%s</strong><br>\n' "$name"
          case "$doc" in
            *.pdf)
              printf '<iframe src="%s" width="100%%" height="90vh" style="border:none;"></iframe><br>\n' "$name"
              ;;
            *)
              printf '<p>Preview not supported. Please download:</p>\n'
              ;;
          esac
          printf '<a href="%s" download>⬇️  Download</a></div>\n' "$name"
        }
      done
      printf '</body></html>\n'
    } > "$dir/index.html"

  done
  echo "✅  Smart recursive gallery generated."
}

generate_dynamic_index() {
  # Generate a bash launcher script that starts busybox httpd with a CGI
  # file browser. Replaces the legacy Python server.
  #
  # Simplifications vs. Python version:
  #   KEPT:    Dir navigation, breadcrumbs, file listing, individual download,
  #            password protection, QR image, client-side search/sort.
  #   DROPPED: File upload, ZIP-bundle download, in-memory chat
  #            (chat lives in its own dedicated server — see start_chat_server).

  cat << 'EOF' > "$PYTHON_FILES_SCRIPT" && chmod +x "$PYTHON_FILES_SCRIPT"
#!/usr/bin/env bash
# QRMe Dynamic File Server — busybox httpd + bash CGI
set -u

PORT="${1:-8000}"
SERVER_DIR="${2:-$PWD}"
PASSWORD="${3:-}"
UPLOAD_FLAG="${4:-false}"

[ -d "$SERVER_DIR" ] || { echo "Error: directory '$SERVER_DIR' does not exist." >&2; exit 1; }
cd "$SERVER_DIR" || exit 1

{
  echo "I:index.html"
  echo "*.sh:/data/data/com.termux/files/usr/bin/bash"
  [ -n "$PASSWORD" ] && echo "/:user:$PASSWORD"
} > httpd.conf

mkdir -p cgi-bin
cat > cgi-bin/browse.sh <<'CGI_EOF'
#!/usr/bin/env bash
# CGI file browser — ?path=subdir to navigate.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT" || exit 1

urlencode() {
  local LC_ALL=C s="$1" out="" i c
  for ((i=0; i<${#s}; i++)); do
    c="${s:i:1}"
    case "$c" in
      [a-zA-Z0-9._~/-]) out+="$c" ;;
      *) printf -v c '%%%02X' "'$c"; out+="$c" ;;
    esac
  done
  printf '%s' "$out"
}

urldecode() {
  local s="${1//+/ }"
  printf '%b' "${s//%/\\x}"
}

html_esc() {
  local s="$1"
  s="${s//&/&amp;}"; s="${s//</&lt;}"; s="${s//>/&gt;}"
  s="${s//\"/&quot;}"; s="${s//\'/&#39;}"
  printf '%s' "$s"
}

human() {
  local b=$1
  if   (( b < 1024 ));            then printf '%d B'   "$b"
  elif (( b < 1048576 ));         then awk -v v="$b" 'BEGIN{printf "%.1f KB", v/1024}'
  elif (( b < 1073741824 ));      then awk -v v="$b" 'BEGIN{printf "%.1f MB", v/1048576}'
  else                                 awk -v v="$b" 'BEGIN{printf "%.1f GB", v/1073741824}'
  fi
}

EXCLUDE='server.cfg server.log cloud.log favicon.ico httpd.conf cgi-bin'

# Parse ?path=... from QUERY_STRING
sub_path=""
q="${QUERY_STRING:-}"
while IFS='&' read -r -d '&' kv || [ -n "$kv" ]; do
  [ -z "$kv" ] && continue
  k="${kv%%=*}"; v="${kv#*=}"
  [ "$k" = "path" ] && sub_path="$(urldecode "$v")"
done <<< "$q&"

# Sanitize: strip leading / and reject traversal.
sub_path="${sub_path#/}"
case "$sub_path" in
  *..*|/*) sub_path="" ;;
esac

target="$ROOT"
[ -n "$sub_path" ] && target="$ROOT/$sub_path"

if [ ! -d "$target" ]; then
  printf 'Status: 404\r\nContent-Type: text/plain\r\n\r\nNot a directory: %s\n' "$sub_path"
  exit 0
fi

printf 'Content-Type: text/html; charset=utf-8\r\n\r\n'

# Breadcrumbs
crumbs='<a href="/cgi-bin/browse.sh">🏠 /</a>'
if [ -n "$sub_path" ]; then
  accum=""
  IFS='/' read -ra parts <<< "$sub_path"
  for p in "${parts[@]}"; do
    accum="${accum:+$accum/}$p"
    crumbs="$crumbs / <a href=\"/cgi-bin/browse.sh?path=$(urlencode "$accum")\">$(html_esc "$p")</a>"
  done
fi

cat <<HEAD
<!DOCTYPE html><html lang="en"><head><meta charset="UTF-8"/>
<meta name="viewport" content="width=device-width,initial-scale=1"/>
<title>📂 QRMe File Server</title>
<style>
body{font-family:system-ui,sans-serif;background:#f4f4f4;color:#333;margin:0;padding:1.5rem}
h2{border-bottom:2px solid #ccc;padding-bottom:.5rem}
.breadcrumb{margin:.5rem 0 1rem;font-size:1em}
.breadcrumb a{text-decoration:none;color:#007bff}
#searchBox{padding:.5rem;width:100%;box-sizing:border-box;margin-bottom:.5rem}
ul{list-style:none;padding:0;margin:0;max-width:900px}
.file-item{background:#fff;border:1px solid #ddd;margin-bottom:.3rem;padding:.6rem;display:flex;align-items:center;gap:.7rem}
.file-item:hover{background:#f9f9f9}
.file-item a{flex-grow:1;text-decoration:none;color:#007bff}
.file-item a:hover{text-decoration:underline}
.size,.time{color:#666;font-size:.9em;white-space:nowrap}
.qr{text-align:center;margin:1rem auto;max-width:200px}
.qr img{max-width:100%;background:#fff;padding:.5rem;border-radius:8px}
.stats{color:#666;margin:.5rem 0}
</style>
</head><body>
<h2>📂 QRMe File Server</h2>
<div class="breadcrumb">$crumbs</div>
HEAD

[ -f "$ROOT/serverdir.png" ] && printf '<div class="qr"><img src="/serverdir.png" alt="QR"></div>\n'

printf '<input id="searchBox" type="text" placeholder="🔎 Filter entries…" oninput="filter(this.value)">\n'
printf '<ul id="fileList">\n'

# Parent link
if [ -n "$sub_path" ]; then
  parent="$(dirname "$sub_path")"
  [ "$parent" = "." ] && parent=""
  parent_url='/cgi-bin/browse.sh'
  [ -n "$parent" ] && parent_url="/cgi-bin/browse.sh?path=$(urlencode "$parent")"
  printf '<li class="file-item"><a href="%s">⬆️ ..</a></li>\n' "$parent_url"
fi

shopt -s nullglob
dirs=() files=()
for entry in "$target"/*; do
  name="${entry##*/}"
  skip=0; for x in $EXCLUDE; do [ "$name" = "$x" ] && skip=1 && break; done
  (( skip )) && continue
  [ -d "$entry" ] && dirs+=("$name") || files+=("$name")
done

# Dirs first
for name in $(printf '%s\n' "${dirs[@]}" | LC_ALL=C sort); do
  href_path="${sub_path:+$sub_path/}$name"
  printf '<li class="file-item"><a href="/cgi-bin/browse.sh?path=%s">📁 %s/</a></li>\n' \
    "$(urlencode "$href_path")" "$(html_esc "$name")"
done

total=0
for name in $(printf '%s\n' "${files[@]}" | LC_ALL=C sort); do
  fp="$target/$name"
  sz=$(stat -c %s "$fp" 2>/dev/null || echo 0)
  total=$((total + sz))
  mt=$(date -r "$fp" '+%Y-%m-%d %H:%M' 2>/dev/null)
  rel="${sub_path:+$sub_path/}$name"
  printf '<li class="file-item" data-size="%s" data-name="%s"><a href="/%s" download>📄 %s</a><span class="size">%s</span><span class="time">%s</span></li>\n' \
    "$sz" "$(html_esc "$name")" "$(urlencode "$rel")" "$(html_esc "$name")" "$(human "$sz")" "$mt"
done
printf '</ul>\n'
printf '<div class="stats">📦 %d files · Total size: %s</div>\n' "${#files[@]}" "$(human "$total")"

cat <<'FOOT'
<script>
function filter(q){q=q.toLowerCase();
 document.querySelectorAll('#fileList .file-item').forEach(li=>{
  const n=(li.dataset.name||li.textContent||'').toLowerCase();
  li.style.display=n.includes(q)?'flex':'none';
 });
}
</script>
</body></html>
FOOT
CGI_EOF
chmod +x cgi-bin/browse.sh

cat > index.html <<'REDIR'
<!DOCTYPE html><html><head>
<meta http-equiv="refresh" content="0;url=/cgi-bin/browse.sh">
<title>📂 QRMe File Server</title></head>
<body><p>Loading file browser… <a href="/cgi-bin/browse.sh">continue</a></p></body></html>
REDIR

echo "📂 Serving files from $SERVER_DIR on port $PORT" >&2
if [ -n "$PASSWORD" ]; then echo "🔒 Password protection enabled." >&2
else                        echo "🚫 Password protection disabled." >&2; fi
if [ "$UPLOAD_FLAG" = "true" ]; then
  echo "⚠️  Upload feature is not supported by the busybox-based server." >&2
fi

exec busybox httpd -f -v -p "0.0.0.0:$PORT" -h "$SERVER_DIR" -c "$SERVER_DIR/httpd.conf"
EOF

  echo "🧰  Dynamic file server launcher (busybox) created!"
}

start_chat_server() {
  # Write a bash launcher that starts busybox httpd with CGI endpoints
  # for a simple polling-based chat. Replaces the legacy Python WebSocket
  # server — WS handshake is not feasible in pure bash/busybox.

  cat << 'EOF' > "$PYTHON_CHAT_SCRIPT" && chmod +x "$PYTHON_CHAT_SCRIPT"
#!/usr/bin/env bash
# QRMe Chat Server — busybox httpd + bash CGI (HTTP polling, no WebSockets).
set -u

PORT="${1:-8000}"
SERVER_DIR="${2:-$PWD}"
ROOM="${3:-QRMe}"

[ -d "$SERVER_DIR" ] || { echo "Error: directory '$SERVER_DIR' does not exist." >&2; exit 1; }
cd "$SERVER_DIR" || exit 1

: > chat.log
rm -f chat.lock

cat > httpd.conf <<'HTTPD'
I:index.html
*.sh:/data/data/com.termux/files/usr/bin/bash
HTTPD

mkdir -p cgi-bin

cat > cgi-bin/poll.sh <<'POLL'
#!/usr/bin/env bash
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LOG="$ROOT/chat.log"
since=0
q="${QUERY_STRING:-}"
[[ "$q" =~ since=([0-9]+) ]] && since="${BASH_REMATCH[1]}"
printf 'Content-Type: application/json; charset=utf-8\r\nCache-Control: no-cache\r\n\r\n'
if [ ! -s "$LOG" ]; then printf '[]\n'; exit 0; fi
awk -v s="$since" -F'|' '
 BEGIN{printf "["}
 NR>s { if(out++) printf ","
        printf "{\"id\":%s,\"ts\":\"%s\",\"user\":\"%s\",\"message\":\"%s\"}", $1, $2, $3, $4 }
 END{printf "]\n"}
' "$LOG"
POLL
chmod +x cgi-bin/poll.sh

cat > cgi-bin/send.sh <<'SEND'
#!/usr/bin/env bash
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LOG="$ROOT/chat.log"
LOCK="$ROOT/chat.lock"
len="${CONTENT_LENGTH:-0}"
body=""
[ "$len" -gt 0 ] && body="$(head -c "$len")"

urldecode() { local s="${1//+/ }"; printf '%b' "${s//%/\\x}"; }
user=""; msg=""
IFS='&' read -ra kvs <<< "$body"
for kv in "${kvs[@]}"; do
  case "$kv" in
    user=*)    user="$(urldecode "${kv#user=}")" ;;
    message=*) msg="$(urldecode "${kv#message=}")" ;;
  esac
done
user="${user:0:50}"; [ -z "$user" ] && user="Anonymous"
msg="${msg:0:500}"
if [ -z "$msg" ]; then
  printf 'Status: 400\r\nContent-Type: text/plain\r\n\r\nempty\n'; exit 0
fi

ts=$(date '+%H:%M:%S')
b64u=$(printf '%s' "$user" | base64 | tr -d '\n')
b64m=$(printf '%s' "$msg"  | base64 | tr -d '\n')

(
  flock -x 200 2>/dev/null
  count=$(wc -l < "$LOG" 2>/dev/null || echo 0)
  id=$(( count + 1 ))
  printf '%s|%s|%s|%s\n' "$id" "$ts" "$b64u" "$b64m" >> "$LOG"
  lines=$(wc -l < "$LOG")
  if (( lines > 500 )); then
    tail -n 400 "$LOG" > "$LOG.tmp" && mv "$LOG.tmp" "$LOG"
  fi
) 200>"$LOCK"

printf 'Content-Type: text/plain\r\n\r\nok\n'
SEND
chmod +x cgi-bin/send.sh

cat > index.html <<HTML
<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8"/>
<meta name="viewport" content="width=device-width,initial-scale=1"/>
<title>💬 ${ROOM} Chat</title>
<style>
 body{font-family:system-ui,sans-serif;max-width:680px;margin:0 auto;padding:1rem;background:#f4f4f4;color:#333}
 h2{text-align:center;margin:.3rem 0 1rem}
 #log{background:#fff;border:1px solid #ddd;border-radius:6px;padding:1rem;height:60vh;overflow-y:auto}
 .msg{margin:.4rem 0;line-height:1.4}
 .meta{color:#888;font-size:.85em;margin-right:.4rem}
 .user{font-weight:600;color:#0077cc}
 form{display:flex;gap:.5rem;margin-top:.7rem}
 #nameInput{width:9rem;padding:.5rem;border:1px solid #ccc;border-radius:4px}
 #msgInput{flex:1;padding:.5rem;border:1px solid #ccc;border-radius:4px}
 button{padding:.5rem 1.1rem;background:#0077cc;color:#fff;border:none;border-radius:4px;cursor:pointer}
 button:hover{background:#005fa3}
</style>
</head><body>
<h2>💬 ${ROOM} Chat</h2>
<div id="log"></div>
<form id="f">
 <input id="nameInput" placeholder="Your name" maxlength="50"/>
 <input id="msgInput" placeholder="Say something…" maxlength="500" autofocus/>
 <button type="submit">Send</button>
</form>
<script>
let since=0;
const log=document.getElementById('log'),
      nameI=document.getElementById('nameInput'),
      msgI=document.getElementById('msgInput');
nameI.value=localStorage.getItem('qrme_chat_name')||'';
nameI.addEventListener('change',()=>localStorage.setItem('qrme_chat_name',nameI.value));
function esc(s){return s.replace(/[&<>]/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;'}[c]));}
function render(items){
 for(const m of items){
  const d=document.createElement('div'); d.className='msg';
  d.innerHTML='<span class="meta">['+m.ts+']</span><span class="user">'+esc(atob(m.user))+':</span> '+esc(atob(m.message));
  log.appendChild(d); since=Math.max(since,m.id);
 }
 if(items.length) log.scrollTop=log.scrollHeight;
}
async function poll(){
 try{const r=await fetch('/cgi-bin/poll.sh?since='+since,{cache:'no-store'});
     if(r.ok) render(await r.json());}catch(e){}
}
document.getElementById('f').addEventListener('submit',async e=>{
 e.preventDefault(); const m=msgI.value.trim(); if(!m)return;
 const body='user='+encodeURIComponent(nameI.value||'Anonymous')+'&message='+encodeURIComponent(m);
 await fetch('/cgi-bin/send.sh',{method:'POST',
  headers:{'Content-Type':'application/x-www-form-urlencoded'},body});
 msgI.value=''; poll();
});
poll(); setInterval(poll,1500);
</script>
</body></html>
HTML

echo "💬 Chat server up on port $PORT (room: $ROOM, dir: $SERVER_DIR)" >&2
exec busybox httpd -f -v -p "0.0.0.0:$PORT" -h "$SERVER_DIR" -c "$SERVER_DIR/httpd.conf"
EOF

  echo "🧰  Chat server launcher (busybox) created!"
  start_server --chat "$WORK_DIR" || return 1
}

human_readable_size() {
  local bytes=$1
  local kib=1024
  local mib=$((kib*kib))
  local gib=$((kib*kib*kib))
  local tib=$((kib*kib*kib*kib))

  if (( bytes >= tib )); then
    printf "%.2f TiB" "$(bc -l <<< "$bytes/$tib")"
  elif (( bytes >= gib )); then
    printf "%.2f GiB" "$(bc -l <<< "$bytes/$gib")"
  elif (( bytes >= mib )); then
    printf "%.2f MiB" "$(bc -l <<< "$bytes/$mib")"
  elif (( bytes >= kib )); then
    printf "%.2f KiB" "$(bc -l <<< "$bytes/$kib")"
  else
    printf "%d B" "$bytes"
  fi
}

calculate_dir_size() {
  local dir="${1:-.}"
  local total_bytes=0
  local file

  while IFS= read -r -d '' file; do
    ((total_bytes += $(stat -c "%s" "$file" 2>/dev/null || echo 0)))
  done < <(find "$dir" -type f -print0)

  local size_human
  size_human=$(human_readable_size "$total_bytes")
  echo "$total_bytes:$size_human"
}

choose_index_mode() {
  local dir choice action
  dir="${1:-$(pwd)}"

  echo ""
  echo -e "\e[1m📤  How would you like to share the files?\e[0m"
  echo ""
  echo "⚡  Dynamic mode means that changes made in the server folder after sharing will also be reflected on server side"
  echo
  echo -e "\e[1m1) 🌀  Dynamic Smart\e[0m  – Auto-updates, optimized previews, 🔒 password protection ⬆️  file uploads 💬 chat server (Recommended)"
  echo ""
  echo -e "\e[1m2) 📂  Dynamic Simple\e[0m – Auto-updates, but basic layout"
  echo ""
  echo -e "\e[1m3) 🧠  Static Smart\e[0m   – One-time snapshot with optimized layout and previews"
  echo ""
  echo -e "\e[1m4) 📦  Static Zipped\e[0m  – One-time snapshot, compressed into a downloadable ZIP"
  echo
  echo -e "\e[1mQ) ❌  Quit and return\e[0m"

  while true; do
    echo ""
    read -rp "👉  Select index mode: " index_mode
    case "$index_mode" in
      1)
	generate_dynamic_index || return 1
	start_server --dynamic || return 1
	return 0
	;;
      2)
	echo "⏭️⏭️ Skipping index generation"
        echo "📂 Serving files dynamically as they are"
	;;
      3)
	generate_smart_index || return 1
	;;

      4)
        local size_byte size_human size_limit
        # Use helper to get total size
        read size_bytes size_human <<< "$(calculate_dir_size "$dir" | tr ':' ' ')"
        size_limit=$((1 * 1024 * 1024 * 1024)) # 1 GB

	if (( size_bytes > size_limit )); then
	  echo "⚠️   Total file size is $size_human."
	  echo "⏳  Generating a ZIP may take a long time."
	  echo "👉  Press [C] ✅ to continue, or any other key 🔄 to choose another index mode."
	  read -r -n1 choice
	  echo

	  [[ "${choice,,}" != "c" ]] && continue
	  generate_zip_index || return 1
	fi
	;;

      5)
	generate_smart_index_simple || return 1 # Test
	;;

      q|Q)
	echo "❌  Cancelled by user"; return 1
	;;
      *)
	invalid; continue
	;;
    esac
    break
  done
  start_server || return 1
}

preview_dir() {
  local dir="${1:-$(pwd)}"

  [[ ! -d "$dir" ]] && echo "❌  Folder not found" && return 1

  [[ ! check_and_clean ]] && echo "❌  Failed directory check" && return 1

  # Get total size
  local total_bytes size_human
  read total_bytes size_human <<< "$(calculate_dir_size "$dir" | tr ':' ' ')"
  echo -e "🧮 Total size of '$dir': $size_human ($total_bytes bytes)\n"

  # Ask for max depth
  while true; do
    read -rp "📏  Set maximum subfolders depth to display (default 20): " MAX_DEPTH
    MAX_DEPTH="${MAX_DEPTH:-20}"
    [[ "$MAX_DEPTH" =~ ^[1-9][0-9]*$ ]] && break
    echo "❌  Please enter a valid positive number." >&2
  done

  local base_name
  base_name=$(basename "$dir")

  # Check for files
  while true; do
    shopt -s nullglob dotglob
    files=("$dir"/*)
    shopt -u nullglob dotglob
    [[ ${#files[@]} -gt 0 ]] && break
    echo "❗️  No files found in $dir"
    echo "🔁  Press [Q] to quit or any key to retry"
    read -r retry
    [[ "${retry,,}" == "q" ]] && echo "❌  Cancelled by user" && return 1
  done

  # Ask for preview
  echo "👀  Preview $base_name contents before starting server?"
  echo "👉  Press [R] to review, [Q] to quit, or Enter to skip."
  read -r -n1 choice
  choice="${choice,,}"
  case "$choice" in
    r) ;;
    q) echo "❌  Cancelled by user."; return 1 ;;
    *) echo "⏭️  Skipping preview."; return 0 ;;
  esac

  echo -e "📋  Previewing contents of: $base_name (Max depth: $MAX_DEPTH)\n"
  echo "=================================================="

  # Initialize counters
  local running_total=0
  local file_count=0

  # File listing
  find "$dir" -maxdepth "$MAX_DEPTH" 2>/dev/null | while read -r file; do
    local name lcfile size_bytes size_human type
    name=$(basename "$file")
    lcfile="${name,,}"
    size_bytes=$(stat -c "%s" "$file" 2>/dev/null || echo 0)
    size_human=$(human_readable_size "$size_bytes")

    ((running_total += size_bytes))
    ((file_count++))

    # Detect type
    if [ -d "$file" ]; then type="📁 Folder"
    elif [[ "$lcfile" =~ \.(jpg|jpeg|png|gif|webp)$ ]]; then type="📸 Image"
    elif [[ "$lcfile" =~ \.(mp4|webm|mov)$ ]]; then type="🎥 Video"
    elif [[ "$lcfile" =~ \.(mp3|ogg|wav)$ ]]; then type="🎧 Audio"
    elif [[ "$lcfile" =~ \.pdf$ ]]; then type="📄 PDF"
    elif [[ "$lcfile" =~ \.(doc|docx)$ ]]; then type="📝 Word"
    elif [[ "$lcfile" =~ \.zip$ ]]; then type="📦 Packed"
    else type="❓ Unknown"
    fi

    printf "%s\t%s\t%s\t%s\n" "$type" "$size_human" "$size_bytes" "$name"

  done | sort | tee >(awk -v total="$running_total" -v count="$file_count" -F'\t' '
    END { printf("      🧮  Total: %d files — %.2f MB  🧮\n", count, total / 1024 / 1024) }
  ') | column -t -s $'\t'

  echo "=================================================="
}

share_box() {
  local dir="$FILES_DIR"
  enter_or_create "$dir"

  ui_msgbox "\
  📥  Please manually copy the files to QRMe share box

  🔍  To locate the share box folder:
  📁  Open your file manager and navigate to:
  📍  QRMe/share_box

  🕒  Press Enter when you're done copying..." "📥 QRMe Share BOX"

  preview_dir || return 1
  choose_index_mode "$dir" || return 1
}

launch_nnn() {
  local launch_dir="${1:-$BASE_DIR}"
  {
    echo "📁  Launching nnn file manager for selection"
    echo "👉  Navigate with arrow keys"
    echo "    Press [Enter] to open folder"
    echo "    Press [Space] to select"
    echo "    Press [Q] to quit"
    echo ""
  } >&2
  sleep 1

  (
    local tmpfile path
    cd "$launch_dir"
    tmpfile="${WORK_DIR}/nnn.txt"
    rm -f "$tmpfile"
    nnn -p "$tmpfile"

    [[ -f "$tmpfile" ]] && path=$(<"$tmpfile") && rm -f "$tmpfile"
    echo "$path" # To capture
  )
}

serve_custom() {
  local mode path dir file prompt

  mode="$1"
  path="$2"

  case "$mode" in
    file|folder|pdf) ;;
    *) ui_msgbox "❌  Invalid mode: $mode"
       return 1 ;;
  esac

  path="$2"

  while true; do
    # If no path argument, launch selection UI
    if [[ -z "$path" ]]; then
      if command -v nnn >/dev/null 2>&1; then
	path=$(launch_nnn)
      else
	path=$(ui_fselect "🔘 📁  Select Server Path" "$BASE_DIR") || return 1
      fi
    fi

    # Validate path
    if [[ -z "$path" ]]; then
      echo "🚪  No valid selection. Exiting..."
      return 1
    fi

    case "$mode" in
      file)
	 if [[ -f "$path" ]]; then
          dir=$(dirname "$path")
          file=$(basename "$path")
          echo "📄  File selected: $file" >&2
          prompt="🚀  Serve this file as direct download link ?"
	else
          echo "❌  You picked a folder not a file! Try again." >&2
	  sleep 2
          path=""
          continue
	fi
	;;

      folder)
	if [[ -d "$path" ]]; then
	  dir="$path"
	  file=""
	  echo "📂  Folder selected: $dir" >&2
	  prompt="🚀  Serve this folder?"
	else
	  echo "❌  You picked a file not a folder! Try again." >&2
	  pause
	  path=""
	  continue
	fi
 	;;

      pdf)
	if [[ -d "$path" ]]; then
	  dir="$path"
	  file=""
	  echo "📚  PDF Library folder: $dir" >&2
	  prompt="🚀  Serve this folder as dynamic PDF library?"
 	else
	  echo "❌  You picked a file not a folder! Try again." >&2
	  path=""
	  pause
	  continue
 	fi
	;;
    esac

    {
      echo "$prompt"
      echo "✅  Press Enter to confirm"
      echo "🔁  Press R to retry"
      echo "❌  Press Q to quit"
    } >&2

    read -rp "" ans
    case "${ans,,}" in
     "")  break ;;
      q)  echo "❌  Cancelled by user"; return 1 ;;
      r)  echo "🔁  Retrying..." >&2
	  pause
	  path="" ;; # Reset
      *)  echo "❌  Invalid Selection" >&2 ;;
    esac
  done

  enter_or_create "$dir" || return 1

  case "$mode" in
    pdf)
      echo "$dir" # Capture
      ;; # No need to redirect echo from now on
    file)
      if ! check_and_clean ; then
        echo "❌  Failed directory check"
        return 1
      fi
      start_server "$file" || return 1
      ;;
    folder)
      preview_dir || return 1
      choose_index_mode "$dir" || return 1
      ;;
  esac

  # Add dir to custom servers list if not there already
  grep -Fxq "$dir" "$CUSTOM_LIST" 2>/dev/null || echo "$dir" >> "$CUSTOM_LIST"
}

file_share() {
  serve_custom "file"
}

folder_share() {
  serve_custom "folder"
}

# Options shown in dialog
files_options=(
  [1]="📄  File Share"
  [2]="📂  Folder Share"
  [3]="📦  Share Box"
)

# Corresponding actions/functions
files_actions=(
  [1]=file_share
  [2]=folder_share
  [3]=share_box
)

#################################

decode_qr() {
  local file img_file output url_file

  file="$1"

  # Check for zbarimg
  if ! command -v zbarimg >/dev/null 2>&1; then
    echo "❌  zbarimg is not installed. Please install it (e.g., sudo apt install zbar-tools)."
    return 1
  fi

  while true; do
    # Use nnn if available
    if command -v nnn >/dev/null 2>&1; then
      file=$(launch_nnn)
    else
      file=$(ui_fselect "🔘 📷  Select QR image to decode" "$BASE_DIR")
    fi

    # Validate selection

    if [[ -z "$file" ]]; then
      echo "🚪  No file selected. Exiting QR Decoder Tool..."
      return 1
    fi

    if [[ ! -f "$file" ]]; then
      echo "❌  Selected file does not exist: $file"
      continue
    fi

    # Confirm image type
    if ! file "$file" | grep -qiE 'image|bitmap'; then
      echo "❌  Selected file is not a valid image."
      continue
    fi
  done

  # Copy and decode
  enter_or_create "$DECODE_DIR"
  img_file="$(basename "$file")"
  cp -f "$file" "$img_file"

  echo "🔍  Decoding QR image..."
  output=$(zbarimg --raw "$img_file" 2>/dev/null)

  if [[ -z "$output" ]]; then
    echo "❌  Failed to decode QR code or no data found."
    return 1
  fi

  url_file="${img_file%.*}.url"
  echo "$output" > "$url_file"

  echo "💾  Saved URL to $url_file"
  echo "✅  Decoded QR code content:"

  if display_qr "$output" "$img_file"; then
    return 0
  else
    echo "⚠️  Could not preview QR visually."
    echo "✅  Decoded QR content:"
    echo "$output"
    return 1
  fi
}

#################################

#################################

connectivity_menu() {
  while true; do
    echo "==================================="
    echo "🔗  Connectivity & Networking  🔗"
    echo "==================================="
    echo ""
    echo "1️⃣   📶  Wi-Fi Network QR"
    echo "2️⃣   🌐  Website URL QR"
    echo ""
    echo "0️⃣   🏠  Back to Main Menu"
    echo ""
    read -p "👉  Select an option: " ans
    echo ""

    case "$ans" in
      1) 	launch_tool "wifi" ;;
      2) 	launch_tool "website";;
      3)	chat_server && start_server --chat ;;
      0) 	break ;;
      *)        invalid ;;
    esac
  done
}

identity_menu() {
  while true; do
    echo "==================================="
    echo "🪪  Personal & Identity  🪪"
    echo "==================================="
    echo ""
    echo "1️⃣  🧑‍  Contact QR"
    echo "2️⃣  📅  Calendar QR"
    echo "3️⃣  📍  Location QR"
    echo "4️⃣  📋  Clipboard QR"
    echo "5️⃣  👥  Social Media QR"
    echo ""
    echo "0️⃣   🏠  Back to Main Menu"
    echo ""
    read -p "👉  Select an option: " ans
    echo ""

    case "$ans" in
      1) 	launch_tool "contacts" ;;
      2) 	launch_tool "calendar";;
      3)        launch_tool "location";;
      4) 	launch_tool "clipboard";;
      5) 	launch_tool "social";;
      0) 	break ;;
      *)        invalid ;;
    esac
  done
}

file_sharing_menu() {
  while true; do
    echo "==================================="
    echo "📤  Files & Media Sharing  📤"
    echo "==================================="
    echo ""
    echo "1️⃣   📄  PDF QR Tool"
    echo "2️⃣   📁  Files QR tool"
    echo "3️⃣   💬  Chat Server"
    echo ""
    echo "0️⃣   🏠  Back to Main Menu"
    echo ""
    read -p "👉  Select an option: " ans
    echo ""
    case "$ans" in
      1) 	launch_tool "pdf" ;;
      2) 	launch_tool "files" ;;
      3)        start_chat_server ;;
      0) 	break ;;
      *)        invalid ;;
    esac
  done
}

utilities_menu() {
  while true; do
    echo "==================================="
    echo "🧰  Tools & Utilities  🧰"
    echo "==================================="
    echo ""
    echo "1️⃣   📷  QR Code Image Decoder"
    echo "2️⃣   📡  Manage Active Servers & Tunnels"
    echo "3️⃣   🧨  Kill All & Clean"
    echo "4️⃣   📊  Servers Analytics"
    echo ""
    echo "0️⃣   🏠  Back to Main Menu"
    echo ""
    read -p "👉  Select an option: " ans
    echo ""

    case "$ans" in
      1) 	decode_qr ;;
      2) 	manage_servers ;;
      3)	manage_servers "$WORK_DIR" ;;
      4)	server_analytics ;;
      0) 	break ;;
      *)        invalid ;;
    esac
  done
}

main_menu() {
  while true; do
    enter_or_create "$WORK_DIR"
    echo ""
    echo "========================================"
    echo "  📲    QRMe Generator Main Menu    📲  "
    echo ""
    echo "       By: Sherif ElGarhy"
    echo "========================================"
    echo ""
    echo "1️⃣   🔗  Connectivity & Networking"
    echo "2️⃣   🪪  Personal & Identity"
    echo "3️⃣   📤  Files & Media Sharing"
    echo "4️⃣   🧰  Tools & Utilities"
    echo ""
    echo "Q)   ❌  Quit & Exit"
    echo ""
    read -rp "👉  Select an option [1 to 4 or Q]: " option
    echo ""

    case "$option" in
      1)	connectivity_menu ;;
      2)	identity_menu ;;
      3)	file_sharing_menu;;
      4)        utilities_menu ;;
    q|Q)	echo "👋  Goodbye!"; exit 0 ;;
      *)	Invalid ;;
    esac
  done
}

#################################

# --- MAIN MENU ---

setup_environment
main_menu
