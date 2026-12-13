#!/usr/bin/env bash

# bin/omarchy-widgets against a store served from a temp folder: the starter
# widgets (no store), install,
# a tampered download, remove, publish's checks before it reaches GitHub (a
# stub gh that fails if it is ever called), and share links.
#
#   test/cli/run.sh        (needs python3, jq, curl, sha256sum: run it on Linux
#                           or in test/desktop's container)

set -uo pipefail

here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
bin=$here/../../bin/omarchy-widgets
t=$(mktemp -d)
trap 'kill $server 2>/dev/null; rm -rf "$t"' EXIT

mkdir -p "$t/store/widgets/ann/clock" "$t/stub"
printf 'widget "clock" {\n  meta { description: "A clock for testing"; version: "1.0"; license: "MIT" }\n  Text { text: "12:00" }\n}\n' >"$t/store/widgets/ann/clock/widget.owl"
sha=$(sha256sum "$t/store/widgets/ann/clock/widget.owl" | cut -d' ' -f1)
jq -n --arg sha "$sha" '{format: 1, widgets: [
  {id: "ann/clock", name: "clock", author: "ann", version: "1.0", description: "A clock for testing", path: "widgets/ann/clock/widget.owl", sha256: $sha, commands: ["date"], requires: {pacman: ["coreutils"]}},
  {id: "ann/bad", name: "bad", author: "ann", version: "1.0", description: "Tampered", path: "widgets/ann/clock/widget.owl", sha256: ("0" * 64)},
  {id: "ann/nosha", name: "nosha", author: "ann", version: "1.0", description: "No digest", path: "widgets/ann/clock/widget.owl"},
  {id: "ann/opt", name: "opt", author: "ann", version: "1.0", description: "An option for a package", path: "widgets/ann/clock/widget.owl", sha256: $sha, requires: {pacman: ["coreutils", "--config=/tmp/x"]}},
  {id: "ann/future", name: "future", author: "ann", version: "1.0", owl: 999, description: "Above the level the runtime runs", path: "widgets/ann/clock/widget.owl", sha256: $sha}
]}' >"$t/store/index.json"

port=$((20000 + RANDOM % 20000))
(cd "$t/store" && exec python3 -m http.server "$port" >/dev/null 2>&1) &
server=$!
for _ in $(seq 50); do curl -fs "http://127.0.0.1:$port/index.json" >/dev/null && break; sleep 0.1; done

printf '#!/bin/sh\necho "gh must not be called" >&2; exit 99\n' >"$t/stub/gh"
chmod +x "$t/stub/gh"
export PATH=$t/stub:$PATH OMARCHY_WIDGETS_STORE=http://127.0.0.1:$port
export OWL_WIDGETS=$t/widgets XDG_STATE_HOME=$t/state XDG_CACHE_HOME=$t/cache
# No agent unless a test gives one: the scripted publish below.
export OMARCHY_WIDGETS_AGENT=$t/no-agent

failed=0
check() { # name, expected exit, expected output, command...
  local name=$1 want=$2 grep=$3; shift 3
  local out code
  out=$("$@" 2>&1); code=$?
  if [[ $code == "$want" ]] && grep -q -- "$grep" <<<"$out"; then echo "ok - $name"
  else echo "not ok - $name (exit $code)"; sed 's/^/    /' <<<"$out"; failed=1; fi
}

# A new board: the starter widgets come from the app, not the store.
check "starter copies the shipped widgets" 0 "" env OMARCHY_WIDGETS_STORE=http://127.0.0.1:1 "$bin" starter
check "all three, as their store names" 0 "" test -f "$t/widgets/market-simonschubert-today.owl" -a -f "$t/widgets/market-simonschubert-fetch.owl" -a -f "$t/widgets/market-simonschubert-koi-pond.owl"
check "byte for byte" 0 "" cmp "$here/../../starter/market-simonschubert-fetch.owl" "$t/widgets/market-simonschubert-fetch.owl"
check "recorded as store installs" 0 "market-simonschubert-fetch.owl" jq -r '."simonschubert/fetch".file' "$t/state/omarchy-widgets/installed.json"
check "with their places" 0 "koi-pond" cat "$t/state/omarchy-widgets/board.json"
rm "$t/widgets/market-simonschubert-today.owl"
check "only once" 0 "" "$bin" starter
check "a removed one stays removed" 1 "" test -e "$t/widgets/market-simonschubert-today.owl"
rm -rf "$t/widgets" "$t/state"

check "a widget above the runtime's owl level is refused" 1 "needs owl 999" "$bin" install --yes ann/future
check "and installs nothing" 1 "" test -e "$t/widgets/market-ann-future.owl"
check "a changed entry is refused" 1 "changed in the store" "$bin" install --yes --sha256="$(printf 'f%.0s' {1..64})" ann/clock
check "and installs nothing" 1 "" test -e "$t/widgets/market-ann-clock.owl"
check "an empty --sha256 is refused" 1 "64 hex digits" "$bin" install --yes --sha256= ann/clock
check "and installs nothing" 1 "" test -e "$t/widgets/market-ann-clock.owl"
check "a short --sha256 is refused" 1 "64 hex digits" "$bin" install --yes --sha256=0000 ann/clock
check "and installs nothing" 1 "" test -e "$t/widgets/market-ann-clock.owl"
check "an entry without a valid digest is refused" 1 "no valid SHA-256" "$bin" install --yes ann/nosha
check "and installs nothing" 1 "" test -e "$t/widgets/market-ann-nosha.owl"
check "a package that reads as an option is refused" 1 "not a package name" "$bin" install --yes --sha256="$sha" ann/opt
check "and installs nothing" 1 "" test -e "$t/widgets/market-ann-opt.owl"
printf 'widget "Deps" {\n  requires { pacman: ["coreutils", "-Syu"] }\n  Text { text: "x" }\n}\n' >"$t/deps.owl"
check "packages refuses a name that reads as an option" 1 "not a package name" "$bin" packages --yes "$t/deps.owl"
printf 'widget "Deps" {\n  requires { pacman: ["coreutils"] }\n  Text { text: "x" }\n}\n' >"$t/deps.owl"
check "packages with valid names" 0 "everything deps.owl needs is installed" "$bin" packages --yes "$t/deps.owl"
check "and installs nothing" 1 "" test -e "$t/widgets/market-ann-clock.owl"
sha=$(jq -r '.widgets[] | select(.id == "ann/clock") | .sha256' "$t/store/index.json")
check "the approved entry installs" 0 "installed" "$bin" install --yes --sha256="$sha" ann/clock
rm "$t/widgets/market-ann-clock.owl"
check "install checks and records" 0 "installed" "$bin" install --yes ann/clock
check "installed as market-<author>-<name>.owl" 0 "" test -f "$t/widgets/market-ann-clock.owl"
check "the record keeps the approved commands" 0 '"date"' jq -c '."ann/clock".commands' "$t/state/omarchy-widgets/installed.json"
check "a tampered download is refused" 1 "doesn't match" "$bin" install --yes ann/bad
check "and leaves nothing behind" 1 "" test -e "$t/widgets/market-ann-bad.owl"
check "an unknown id" 1 "no widget" "$bin" install --yes ann/none
check "a malformed id" 1 "not a store id" "$bin" install --yes "../x"
check "remove" 0 "removed" "$bin" remove ann/clock
check "removed from disk" 1 "" test -e "$t/widgets/market-ann-clock.owl"

printf 'widget "Mine" {\n  Text { text: "x" }\n}\n' >"$t/mine.owl"
cp "$t/store/widgets/ann/clock/widget.owl" "$t/market-ann-clock.owl"
check "publish refuses a store copy" 1 "came from the store" "$bin" publish --yes "$t/market-ann-clock.owl"
check "publish needs meta" 1 "needs meta" "$bin" publish --yes "$t/mine.owl"
printf 'widget "Mine" {\n  meta { description: "short"; version: "1.0"; license: "MIT" }\n}\n' >"$t/mine.owl"
check "publish checks the description" 1 "10 to 200" "$bin" publish --yes "$t/mine.owl"

# Without an agent, publish shows all that goes up before it asks: the whole
# widget and the same-name preview image (a gh that knows no fork stops it there).
mkdir -p "$t/stub-pub"
printf '#!/bin/sh
case "$1 $2" in
  "auth status") exit 0 ;;
  "api user") echo tester ;;
  *) exit 1 ;;
esac
' >"$t/stub-pub/gh"
printf '#!/bin/sh
exit 22
' >"$t/stub-pub/curl"
chmod +x "$t/stub-pub/gh" "$t/stub-pub/curl"
printf 'widget "Mine" {
  meta { description: "A widget of mine"; version: "1.0"; license: "MIT" }
  Text { text: "secret-looking-line" }
}
' >"$t/mine.owl"
printf 'PNG' >"$t/mine.png"
check "publish shows the whole widget" 1 "secret-looking-line" env PATH="$t/stub-pub:$PATH" "$bin" publish --yes "$t/mine.owl"
check "and names the preview image it would add" 1 "preview image $t/mine.png" env PATH="$t/stub-pub:$PATH" "$bin" publish --yes "$t/mine.owl"
check "and asks about it on its own" 1 "Include the preview image?" sh -c "printf 'n\\nn\\n' | script -qec \"PATH='$t/stub-pub:$PATH' '$bin' publish '$t/mine.owl'\" /dev/null"
check "then which files the pull request holds" 1 "with only the widget" sh -c "printf 'n\\nn\\n' | script -qec \"PATH='$t/stub-pub:$PATH' '$bin' publish '$t/mine.owl'\" /dev/null"

# Through to the pull request, against local repos for the store and a fork:
# each publish clones the fork afresh, and commits only the confirmed files,
# whatever an earlier, interrupted attempt left behind.
mkdir -p "$t/remote/SimonSchubert" "$t/remote/tester" "$t/seed"
git -C "$t/seed" init -q -b main
git -C "$t/seed" -c user.name=t -c user.email=t@t commit -q --allow-empty -m store
git clone -q --bare "$t/seed" "$t/remote/SimonSchubert/omarchy-widgets.git"
git clone -q --bare "$t/seed" "$t/remote/tester/omarchy-widgets.git"
git -C "$t/remote/SimonSchubert/omarchy-widgets.git" config uploadpack.allowFilter true
git -C "$t/remote/tester/omarchy-widgets.git" config uploadpack.allowFilter true
cat >"$t/stub-pub/gh" <<'GH'
#!/bin/sh
case "$1 $2" in
  "auth status" | "repo fork") exit 0 ;;
  "api user") case "$*" in *.id*) echo 7 ;; *) echo tester ;; esac ;;
  "api repos/tester/omarchy-widgets") echo tester/omarchy-widgets ;;
  "auth git-credential") exit 0 ;;
  "pr list") exit 0 ;;
  "pr create") echo "https://example.invalid/pr/1" ;;
  *) exit 1 ;;
esac
GH
mkdir -p "$t/cache/omarchy-widgets/fork/widgets/tester/mine"
printf 'PNG' >"$t/cache/omarchy-widgets/fork/widgets/tester/mine/preview.png"
pub() { # answers for: the preview, the pull request
  sh -c "printf '$1\\n$2\\n' | script -qec \"env PATH='$t/stub-pub:$PATH' GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=url.file://$t/remote/.insteadOf GIT_CONFIG_VALUE_0=https://github.com/ '$bin' publish '$t/mine.owl'\" /dev/null"
}
check "publish opens the pull request" 0 "Opened https://example.invalid/pr/1" pub n y
check "with only the widget when the preview is declined" 0 "^widgets/tester/mine/widget.owl$" sh -c "git -C '$t/remote/tester/omarchy-widgets.git' ls-tree -r --name-only widget/mine | tee /dev/stderr | grep -v preview"
check "no preview from an earlier attempt" 1 "" sh -c "git -C '$t/remote/tester/omarchy-widgets.git' ls-tree -r --name-only widget/mine | grep preview"
check "and no clone kept between attempts" 1 "" test -e "$t/cache/omarchy-widgets/fork"
check "a yes adds the preview" 0 "Opened" pub y y
check "as preview.png" 0 "preview.png" git -C "$t/remote/tester/omarchy-widgets.git" ls-tree -r --name-only widget/mine
rm "$t/mine.png"

# With Omarchy's agent, as on the phone: edit, check and publish start it in
# the widgets folder with a prompt about the file (a stub records them).
printf '#!/bin/sh\n{ pwd; printf "%%s\\n" "$@"; } >>"%s/agent.log"\n' "$t" >"$t/stub/agent"
chmod +x "$t/stub/agent"
mkdir -p "$t/widgets"
printf 'widget "Ours" {\n  Text { text: "x" }\n}\n' >"$t/widgets/ours.owl"
for c in edit check publish; do
  : >"$t/agent.log"
  check "$c starts the agent" 0 "Opened your agent" env OMARCHY_WIDGETS_AGENT="$t/stub/agent" "$bin" "$c" "$t/widgets/ours.owl"
  for _ in $(seq 20); do [[ -s $t/agent.log ]] && break; sleep 0.1; done
  check "$c: in the widgets folder, about the file" 0 "ours.owl" sh -c "head -1 '$t/agent.log' | grep -qx '$t/widgets' && cat '$t/agent.log'"
done
check "publish with an agent still refuses a store copy" 1 "came from the store" env OMARCHY_WIDGETS_AGENT="$t/stub/agent" "$bin" publish "$t/market-ann-clock.owl"

# Sharing: a link the launcher reads (Share.kt), and back.
printf 'widget "Hi There" {\n  Text { text: "hi" }\n}\n' >"$t/hi.owl"
link=$("$bin" share "$t/hi.owl")
check "share makes a store link" 0 "^https://simonschubert.github.io/omarchy-widgets/w#owl1\." echo "$link"
check "import adds it as shared-<name>.owl" 0 "added" "$bin" import --yes "$link"
check "and the file is the same" 0 "" cmp "$t/hi.owl" "$t/widgets/shared-hi-there.owl"
check "the launcher's own link imports" 0 "added" "$bin" import --yes "owl1.K89MSU8tUVDKyFRSqOZSUAhJrShRqFYoAVJWENFarlouAA"
check "a damaged link is refused" 1 "damaged\|not a widget" "$bin" import --yes "owl1.AAAAbroken"
head -c 4000 /dev/urandom | base64 >"$t/big.owl"
check "a widget too big for one code says so" 0 "too big for one QR code" "$bin" share "$t/big.owl"
check "and still gives its link" 0 "#owl1\." "$bin" share "$t/big.owl"
"$bin" share --png="$t/big.png" "$t/big.owl" >/dev/null 2>&1
check "without a code" 1 "" test -e "$t/big.png"
check "share - takes a widget on stdin" 0 "^$link$" sh -c "'$bin' share - <'$t/hi.owl'"
head -c 1600000 /dev/zero | tr '\0' a >"$t/huge.owl"
check "one over the launcher's 1.5 MB is refused" 1 "over 1536 KB" "$bin" share "$t/huge.owl"
bomb=$(head -c 5000000 /dev/zero | perl -MIO::Compress::RawDeflate=rawdeflate -MMIME::Base64=encode_base64url -e 'local $/; my $in = <STDIN>; rawdeflate(\$in => \my $out); print "owl1.", encode_base64url($out)')
check "a link that unpacks huge is refused" 1 "over 1536 KB" "$bin" import --yes "$bomb"
# Too big for one code: the launcher's link holds a dpaste id instead.
cp "$t/hi.owl" "$t/store/AbCd1234.txt"
export OMARCHY_WIDGETS_PASTE=http://127.0.0.1:$port
check "a dpaste link imports" 0 "added" "$bin" import --yes "https://simonschubert.github.io/omarchy-widgets/w#dpaste.AbCd1234"
check "and the file is the pasted one" 0 "" cmp "$t/hi.owl" "$t/widgets/shared-hi-there.owl"
check "an expired paste says so" 1 "expired" "$bin" import --yes "https://simonschubert.github.io/omarchy-widgets/w#dpaste.Gone1234"
head -c 1600000 /dev/zero | tr '\0' a >"$t/store/Huge1234.txt"
check "a paste over 1.5 MB is refused" 1 "over 1536 KB" "$bin" import --yes "w#dpaste.Huge1234"
# share --upload, to a stand-in for dpaste.com that keeps what it was sent.
cat >"$t/paste.py" <<'EOF'
import http.server, sys, urllib.parse
class H(http.server.BaseHTTPRequestHandler):
    def do_POST(self):
        f = urllib.parse.parse_qs(self.rfile.read(int(self.headers["Content-Length"])).decode(), keep_blank_values=True)
        open(sys.argv[2] + "/pasted", "w", newline="").write(f["content"][0])
        open(sys.argv[2] + "/days", "w").write(f["expiry_days"][0] + " " + self.path)
        ok = "refuse me" not in f["content"][0]
        if "hang up" in f["content"][0]: return
        self.send_response(201 if ok else 429); self.end_headers()
        self.wfile.write(b"https://dpaste.com/NewOne123\n")
    def log_message(self, *a): pass
http.server.HTTPServer(("127.0.0.1", int(sys.argv[1])), H).serve_forever()
EOF
python3 "$t/paste.py" "$((port + 1))" "$t" &
paste=$!
trap 'kill $server $paste 2>/dev/null; rm -rf "$t"' EXIT
for _ in $(seq 50); do (: >"/dev/tcp/127.0.0.1/$((port + 1))") 2>/dev/null && break; sleep 0.1; done
up=(env OMARCHY_WIDGETS_PASTE="http://127.0.0.1:$((port + 1))" "$bin" share --upload)
check "share --upload gives a short link" 0 "^https://simonschubert.github.io/omarchy-widgets/w#dpaste\.NewOne123$" "${up[@]}" "$t/big.owl"
check "to the whole file" 0 "" cmp "$t/big.owl" "$t/pasted"
check "for 7 days" 0 "^7 /api/v2/$" cat "$t/days"
echo "refuse me" >"$t/refused.owl"
check "an upload that's refused says so" 1 "dpaste.com said 429" "${up[@]}" "$t/refused.owl"
check "and one that can't be made" 1 "can't reach dpaste.com" env OMARCHY_WIDGETS_PASTE=http://127.0.0.1:1 "$bin" share --upload "$t/big.owl"
echo "hang up" >"$t/cut.owl"
check "one that may have gone through says so" 1 "may be on it, public" "${up[@]}" "$t/cut.owl"
# Nothing goes up when its code can't be drawn.
mkdir -p "$t/stub-noqr" "$t/stub-badqr" "$t/stub-onceqr"
for c in bash env sed basename wc mktemp rm cat curl tr dirname readlink; do ln -sf "$(command -v "$c")" "$t/stub-noqr/$c"; done
printf '#!/bin/sh\nexit 1\n' >"$t/stub-badqr/qrencode"
# Draws the first code and no other.
printf '#!/bin/sh\n[ -e "%s/drawn" ] && exit 1\n: >"%s/drawn"\nfor a; do last=$a; done\necho png >"$last"\n' "$t" "$t" >"$t/stub-onceqr/qrencode"
chmod +x "$t"/stub-*qr/qrencode
rm -f "$t/pasted"
check "an upload without qrencode stops first" 1 "qrencode is not installed" env PATH="$t/stub-noqr" "${up[@]}" --png="$t/up.png" "$t/big.owl"
check "so does one whose code can't be drawn" 1 "nothing was uploaded" env PATH="$t/stub-badqr:$PATH" "${up[@]}" --png="$t/up.png" "$t/big.owl"
check "and one whose code can't be written" 1 "nothing was uploaded" env PATH="$t/stub-onceqr:$PATH" "${up[@]}" --png="$t/no/such/up.png" "$t/big.owl"
check "nothing was sent" 1 "" test -e "$t/pasted"
rm -f "$t/drawn"
check "a code that fails after the upload still gives the link" 1 "w#dpaste\.NewOne123" env PATH="$t/stub-onceqr:$PATH" "${up[@]}" --png="$t/up.png" "$t/big.owl"
# The certificate dpaste.com leaves out: found by its hash, and vouched for by a root systems have.
if command -v openssl >/dev/null && [[ -f /etc/ssl/certs/ca-certificates.crt ]]; then
  for c in "$here"/../../certs/*.0; do
    check "$(basename "$c") is named by its hash" 0 "^$(basename "$c" .0)$" openssl x509 -in "$c" -noout -hash
    check "and signed by a trusted root" 0 "OK" openssl verify -CAfile /etc/ssl/certs/ca-certificates.crt "$c"
  done
fi
if command -v qrencode >/dev/null; then
  check "share --png draws the code" 0 "" "$bin" share --png="$t/qr.png" "$t/hi.owl"
  check "a PNG" 0 "PNG" file "$t/qr.png"
  check "readable only by you" 0 "^600$" stat -c %a "$t/qr.png"
fi
# The link holds the whole widget: qrencode reads it on stdin, never as an
# argument other local users can see.
mkdir -p "$t/stub-qr"
printf '#!/bin/sh
printf "%%s\n" "$@" >"%s/qr.args"
cat >"%s/qr.stdin"
' "$t" "$t" >"$t/stub-qr/qrencode"
chmod +x "$t/stub-qr/qrencode"
env PATH="$t/stub-qr:$PATH" "$bin" share --png="$t/qr2.png" "$t/hi.owl" >/dev/null 2>&1
check "qrencode gets the link on stdin" 0 "^https://.*#owl1\." cat "$t/qr.stdin"
check "and not as an argument" 0 "" sh -c "! grep -q owl1 '$t/qr.args'"

exit $failed
