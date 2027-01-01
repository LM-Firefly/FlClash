# Copies the staged app beside the bundle so both renames stay on one volume,
# where a rename cannot leave half an app.
pid=$1 app=$2 staged=$3 marker=$4 tag=$5 opener=$6 ticks=$7
dir=$(dirname "$app")
name=$(basename "$app")
new="$dir/.$name.new.$$"
old="$dir/.$name.old.$$"
lock="$marker.lock"
mkdir "$lock" 2>/dev/null || exit 0
fail() {
  printf '%s\n%s\n' "$tag" "$1" > "$marker"
}
reopen() {
  rmdir "$lock"
  "$opener" "$app"
}
running() {
  case $(ps -p "$pid" -o comm= 2>/dev/null) in
  "$app"/Contents/MacOS/*) return 0 ;;
  esac
  return 1
}
waited=0
while running; do
  waited=$((waited + 1))
  if [ "$waited" -gt "$ticks" ]; then
    fail 'the app did not exit'
    reopen
    exit 1
  fi
  sleep 0.1
done
host="$app/Contents/Library/LoginItems/FlClashHost.app/Contents/MacOS/FlClashHost"
if ! error=$("$host" --quit 2>&1); then
  fail "the background process did not exit: $error"
  reopen
  exit 1
fi
for leftover in "$dir/.$name".old.* "$dir/.$name".new.*; do
  [ -e "$leftover" ] && rm -rf "$leftover" 2>/dev/null
done
if ! error=$(ditto "$staged" "$new" 2>&1); then
  fail "$error"
  rm -rf "$new"
  reopen
  exit 1
fi
if ! error=$(mv "$app" "$old" 2>&1); then
  fail "$error"
  rm -rf "$new"
  reopen
  exit 1
fi
if ! error=$(mv "$new" "$app" 2>&1); then
  if [ -e "$app" ] || ! mv "$old" "$app" 2>/dev/null; then
    fail "$error; the old app is at $old"
    rmdir "$lock"
    exit 1
  fi
  fail "$error"
  rm -rf "$new"
  reopen
  exit 1
fi
rm -rf "$old" 2>/dev/null
reopen
