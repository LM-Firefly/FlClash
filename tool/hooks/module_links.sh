#!/usr/bin/env bash
# Prints `<file>:<line>:<URL>` for each link to a module or script in the text
# files given, or in standard input, and fails when there is one.

set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

reserved_host='(^|\.)(test|example|invalid|localhost|local)$|(^|\.)example\.(com|net|org)$|^127(\.[0-9]+){3}$|^::1$'
github_raw='^/[^/]+/[^/]+/raw(/|$)'
# A script line, an install link or an escaped string goes on after the file name.
module_file='\.(sgmodule|plugin|snippet|conf|stoverride|js)($|[],&;)\])'
# The authority ends at `/` or at a character no host name holds.
past_host='[],&;)/]*'

listed_link() {
  local prefix
  while read -r prefix _; do
    prefix="${prefix%$'\r'}"
    [[ -n "$prefix" && "$prefix" != \#* && "$1" == "$prefix"* ]] && return 0
  done <"$script_dir/mitm_links.txt"
  return 1
}

module_link() {
  local rest bracketed='' name authority host location
  rest="$(tr '[:upper:]' '[:lower:]' <<<"${1#*://}")"
  rest="${rest%%[?#]*}"
  if [[ "$rest" == \[*\]* ]]; then
    bracketed="${rest%%\]*}]"
    rest="${rest#*\]}"
  fi
  name="${rest%%$past_host}"
  authority="$bracketed$name"
  location="${rest#"$name"}"
  [[ "$location" == /* ]] || location=''
  host="${authority##*@}"
  # A URL written as a pattern, `a\.test`.
  host="${host//\\/}"
  if [[ "$host" == \[* ]]; then
    host="${host#\[}"
    host="${host%%\]*}"
  else
    host="${host%%:*}"
  fi
  host="${host%.}"
  [[ "$host" == raw.githubusercontent.com ]] && return 0
  [[ "$host" == github.com || "$host" == www.github.com ]] &&
    [[ "$location" =~ $github_raw ]] && return 0
  [[ "$location" =~ $module_file && ! "$host" =~ $reserved_host ]]
}

# Every link reported has one of these words, and few URLs do.
words='sgmodule|plugin|snippet|conf|stoverride|js|raw'
urls="$(LC_ALL=C grep -IHnoiE 'https?://[]A-Za-z0-9._~:/?#@!$&()*+,;=%{}\[-]+' -- "${@:--}" |
  grep -iE "$words" || true)"
nested_url='[Hh][Tt][Tt][Pp][Ss]?://.*$'
found=0

while IFS= read -r entry; do
  url="${entry#*:*:}"
  place="${entry%"$url"}"
  while [[ -n "$url" ]]; do
    link="$url"
    while [[ "$link" == *[].,\;:!?*\)}] ]]; do link="${link%?}"; done
    if module_link "$link" && ! listed_link "$link"; then
      printf '%s%s\n' "$place" "$link"
      found=1
    fi
    if [[ "${url#*://}" =~ $nested_url ]]; then url="${BASH_REMATCH[0]}"; else url=''; fi
  done
done <<<"$urls"

exit "$found"
