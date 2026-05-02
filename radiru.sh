#!/bin/sh

# constants
TRUE="true"
NINDENT=2
VALUE_IN_SAME=0  # extract value from a connected form (-n1, --num1)
VALUE_IN_NEXT=1  # extract value from an unconnected form (-n 1, --num 1)
EXTRACT_FAILED=2 # extract failed (missing or invalid value)
UNDEFINED_VALUE="extract failed (pid $$)"

# default values
channel="AM"
station="Tokyo"
duration=60
warning=""

# command requirements
commands_required="mpv ffmpeg curl"

# messages
PROGNAME=${0##*/}
USAGE="Usage:
  $PROGNAME [options]"
OPTIONS="Options:
  -c|--channel AM|FM    (default: $channel)
  -s|--station Sapporo|Sendai|Tokyo|Nagoya|Osaka|Hiroshima|Matsuyama|Fukuoka
                           (default: $station)
  -o|--output FILE.mp3  Output file name (records instead of live playing) 
  -d|--duration D       Recording duration in seconds (default: $duration)
  -h|--help             Show this usage and exit.
"
DESCRIPTION="Description:
Play or record NHK radiru program."
WARNING_HEAD="**Warning:** Type \"$PROGNAME --help\" for usage."

# functions
append_warning_f() {
  [ -z "$warning" ] && warning="$1" || warning="$warning$(printf '\n%s' "$1")"
}

test_arg_value_f() {
  case $1 in -*) return 1 ;; esac  # doesn't look like arg value
  return 0
}

url_broadcasts_f() { # derived from https://www.nhk.or.jp/radio/config/config_web.xml
  lowercase_f() { printf "%s\n" "$1" | tr '[:upper:]' '[:lower:]'; }
  ch="$(lowercase_f "$1")"
  station="$(lowercase_f "$2")"
  case "$ch" in                         
    am|fm) case "$station" in
      sapporo)   case "$ch" in am) id=6;;  fm) id=7;;  esac;;
      sendai)    case "$ch" in am) id=8;;  fm) id=9;;  esac;;
      tokyo)     case "$ch" in am) id=3;;  fm) id=5;;  esac;;
      nagoya)    case "$ch" in am) id=10;; fm) id=11;; esac;;
      osaka)     case "$ch" in am) id=12;; fm) id=13;; esac;;
      hiroshima) case "$ch" in am) id=14;; fm) id=15;; esac;;
      matsuyama) case "$ch" in am) id=16;; fm) id=17;; esac;;
      fukuoka)   case "$ch" in am) id=18;; fm) id=19;; esac;;
      *) return 1;;
      esac;;
    *) return 1;;
  esac
  printf '%s' "https://simul.drdi.st.nhk/live/${id}/joined/master.m3u8"
}

check_url_f() {
  url=$1
  http_code=$(curl -s -o /dev/null -w "%{http_code}" --max-time 5 "$url") || return 1
  case $http_code in
    [23]??) return 0 ;;
    *)      return 1 ;;
  esac
}

extract_opt_value_in_same_f() {  # Extract optional argument value from the connected forms such as -n1, --num1, -n=1, or --num=1 using option prefix -n--num asigned by $1.
  prefix="$1"  # e.g. -n, --num, or -n--num
  opt_value="$2"  # initial value (from current argument)
  prefix="$(printf '%s' "$prefix" | sed 's/\([^ -]\)-/\1 -/g')"  # split prefix by inserting a space before '-'.
  prefix="$prefix ="  # append "=" as a delimiter for stripping
  for p in $prefix; do
    opt_value=${opt_value#"$p"}  # extract the value by stripping prefix
  done
  printf '%s' "$opt_value"
}

extract_opt_value_f() {  # Extract optional argument value futhermore from the unconnected forms such as -n 1, --num 1, -n= 1, or --num= 1
  prefix="$1"  # e.g. -n, --num, or -n--num
  current_token="$2"  # same-token (connected) form assumed at first
  next_token="$3"  # next token being searched for if not found at the current
  opt_value=$(extract_opt_value_in_same_f "$prefix" "$current_token")
  if [ -n "$opt_value" ]; then  # first, try same-token form
    printf '%s' "$opt_value"
    return $VALUE_IN_SAME
  elif [ $# -ge 3 ] && test_arg_value_f "$next_token"; then  # next, try next-token
    printf '%s' "$3"
    return $VALUE_IN_NEXT
  else  # failed
    printf '%s' "$UNDEFINED_VALUE"
    return $EXTRACT_FAILED
  fi
}

for c in $commands_required; do
  command -v "$c" >/dev/null 2>&1 || missing="${missing}${missing:+ }$c"
done
[ -n "$missing" ] && append_warning_f "Required Command: $missing"

# parse optional arguments
while [ $# -gt 0 ]; do
  opt_token="$1"
  case "$opt_token" in
    -c*|--channel*)  channel=$(extract_opt_value_f -c--channel "$@");;
    -s*|--station*)  station=$(extract_opt_value_f -s--station "$@");;
    -o*|--output*)   output_file=$(extract_opt_value_f -o-output "$@");;
    -d*|--duration*) duration=$(extract_opt_value_f -d--duration "$@");;
    -h|--help )      help_enabled=$TRUE;;
    *)               append_warning_f "Unknown argument: '$opt_token'"; break;;
  esac
  shift_additional=$?
  if [ $shift_additional -lt $EXTRACT_FAILED ]; then
    shift $shift_additional  # 0: default, 1: extract_opt_value_f successfully extracts the next arg
  else
    append_warning_f "Option '${opt_token%=}' requires an argument"
  fi
  shift
done

if url_broadcasts="$(url_broadcasts_f "$channel" "$station")"; then
  check_url_f "$url_broadcasts" || append_warning_f "Not accessible url: $url_broadcasts"
else
  append_warning_f "Unknown channel or station"
fi

for c in $commands_required; do
  command -v "$c" 1>/dev/null || append_warning_f "Required Command: $c"
done

# warn or show usage instruction
text_style_f() { ESC=$(printf '\033'); printf "${ESC}[%dm" "$1"; }
NORMALFACE="$(text_style_f 0)" 
if [ -n "$help_enabled" ]; then
  printf '%s\n' "$USAGE"
  if [ -n "$DESCRIPTION" ]; then
    format_text_block_f() {
      fmt_f() {
        LINE_WIDTH=80  # the traditional column width
        w="-w$((LINE_WIDTH - 1))"  # option for fmt
        fmt "$w" </dev/null >/dev/null 2>&1 || unset w  # dry run for the option
        fmt "$w"
      }
      awk -v n="$NINDENT" '/^[A-Z].*:$/ {print; next}{printf "%*s%s\n", n, "", $0}' | fmt_f
    }
    printf '\n%s\n' "$DESCRIPTION" | format_text_block_f
  fi
  if [ -n "$OPTIONS" ]; then
    decorate_f() {
      [ -t 1 ] || { cat; return; }  # stop decoration
      GREEN="$(text_style_f 36)" BAR="$GREEN|$NORMALFACE" UNDERLINE="$(text_style_f 4)"
      sed "s/|/$BAR/g" |
      sed "s/\( \)\([A-Z][A-Z]*\)\([^ A-Z]*\)\(  \)/\1${UNDERLINE}\2${NORMALFACE}\3\4/"  # underline uppercase variable names
    }
    printf '\n%s' "$OPTIONS" | decorate_f
  fi
  [ -n "$EXAMPLES" ] && printf '\n%s\n' "$EXAMPLES"
  if [ -n "$commands_required" ]; then
    s="$(printf '%s' "$commands_required" | sed "s/ /, /g")"
    printf '\n%s\n' "Required commands: $s"
  fi
fi
if [ -n "$warning" ]; then
  magenta_f() {  #  emphasize **strings** as colored magenta
    MAGENTA="$(text_style_f 31)"
    sed "s/\*\*\([^_]*\)\*\*/${MAGENTA}\1${NORMALFACE}/g"
  }
  printf '%s\n' "$WARNING_HEAD" | magenta_f  >&2
  printf '%s\n' "$warning" | sed 's/^/- /' >&2
  exit 1
fi
[ -n "$help_enabled" ] && exit

# main
if [ -z "$output_file" ]; then
  mpv --really-quiet "$url_broadcasts"
else
  ffmpeg -y -v 0 -i "$url_broadcasts" -t "$duration" "$output_file" || printf '%s\n' "error in ffmpeg" >&2
fi
