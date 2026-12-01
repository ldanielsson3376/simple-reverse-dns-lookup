#!/usr/bin/env bash
#
# Tests for simple_reverse_dns_lookup.sh.
#
# These tests never touch the network. They put a fake `dig` on PATH that
# answers from a small hand-written table, so the assertions are about our
# parsing and argument handling, not about the state of the DNS root.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LIB="$SCRIPT_DIR/simple_reverse_dns_lookup.sh"

# shellcheck source=simple_reverse_dns_lookup.sh
. "$LIB"

# --- tiny TAP-ish harness ---------------------------------------------------

failures=0
tests=0

assert_eq() {
    local expected="$1"
    local actual="$2"
    local label="$3"
    tests=$((tests + 1))
    if [ "$expected" = "$actual" ]; then
        printf 'ok %d - %s\n' "$tests" "$label"
    else
        printf 'not ok %d - %s\n' "$tests" "$label"
        printf '#   expected: %s\n' "$expected"
        printf '#   actual:   %s\n' "$actual"
        failures=$((failures + 1))
    fi
}

assert_status() {
    local expected="$1"
    local actual="$2"
    local label="$3"
    tests=$((tests + 1))
    if [ "$expected" = "$actual" ]; then
        printf 'ok %d - %s\n' "$tests" "$label"
    else
        printf 'not ok %d - %s\n' "$tests" "$label"
        printf '#   expected status: %s\n' "$expected"
        printf '#   actual status:   %s\n' "$actual"
        failures=$((failures + 1))
    fi
}

# --- fake dig ---------------------------------------------------------------
#
# The fake dig understands exactly the invocation the library makes:
#     dig +short -x <address>
# and answers from a table. Anything else is a loud failure, so that a future
# change to the library's invocation is caught by the tests rather than silently
# passing.

fake_dig_dir="$(mktemp -d)"
trap 'rm -rf "$fake_dig_dir"' EXIT

cat > "$fake_dig_dir/dig" <<'FAKE_DIG'
#!/usr/bin/env bash
set -euo pipefail

if [ "$#" -ne 3 ] || [ "$1" != "+short" ] || [ "$2" != "-x" ]; then
    printf 'fake dig: unexpected invocation: %s\n' "$*" >&2
    exit 99
fi

case "$3" in
    # A single PTR record.
    192.0.2.10) printf 'host10.example.test.\n' ;;
    # Several PTR records, to prove we keep them all and in order.
    192.0.2.20) printf 'first.example.test.\nsecond.example.test.\n' ;;
    # An IPv6 address, to prove we do not assume dotted-quad input.
    2001:db8::1) printf 'v6.example.test.\n' ;;
    # No PTR record: dig prints nothing and exits 0.
    192.0.2.30) : ;;
    # Anything else: no record either. Keeps the table explicit.
    *) : ;;
esac
FAKE_DIG
chmod +x "$fake_dig_dir/dig"

export PATH="$fake_dig_dir:$PATH"

# --- tests ------------------------------------------------------------------

# 1. The happy path: one PTR record.
result="$(reverse_dns_lookup 192.0.2.10)"
assert_eq 'host10.example.test.' "$result" "single PTR record is printed"

# 2. Several PTR records are all kept, in resolver order.
result="$(reverse_dns_lookup 192.0.2.20)"
assert_eq $'first.example.test.\nsecond.example.test.' "$result" \
    "multiple PTR records are all printed in order"

# 3. IPv6 input is passed through to dig unchanged.
result="$(reverse_dns_lookup 2001:db8::1)"
assert_eq 'v6.example.test.' "$result" "IPv6 address is looked up"

# 4. A name with no PTR record prints nothing and still succeeds. This is the
#    awkward edge: most addresses have no PTR, and that is not an error.
result="$(reverse_dns_lookup 192.0.2.30)"
assert_eq '' "$result" "missing PTR record produces no output"
status=0
reverse_dns_lookup 192.0.2.30 >/dev/null 2>&1 || status=$?
assert_status 0 "$status" "missing PTR record still exits 0"

# 5. Wrong arity is rejected, and the message goes to stderr, not stdout.
status=0
stdout="$(reverse_dns_lookup 2>/dev/null)" || status=$?
assert_status 1 "$status" "zero arguments exits 1"
assert_eq '' "$stdout" "zero arguments prints nothing on stdout"

status=0
reverse_dns_lookup 192.0.2.10 extra >/dev/null 2>&1 || status=$?
assert_status 1 "$status" "two arguments exits 1"

# 6. An empty address is rejected before dig is ever consulted.
status=0
reverse_dns_lookup '' >/dev/null 2>&1 || status=$?
assert_status 1 "$status" "empty address exits 1"

# 7. reverse_dns_lookup_first returns only the first name.
result="$(reverse_dns_lookup_first 192.0.2.20)"
assert_eq 'first.example.test.' "$result" "first wrapper returns the first PTR record"

# 8. reverse_dns_lookup_first on a missing record prints nothing, and in
#    particular does not print a blank line.
result="$(reverse_dns_lookup_first 192.0.2.30)"
assert_eq '' "$result" "first wrapper prints nothing for a missing record"

# 9. reverse_dns_lookup_first propagates the arity failure.
status=0
reverse_dns_lookup_first >/dev/null 2>&1 || status=$?
assert_status 1 "$status" "first wrapper propagates argument errors"

# 10. The library really does invoke dig: a broken dig on PATH must surface.
#     We shadow dig with one that fails, and check the failure is visible.
bad_dir="$(mktemp -d)"
cat > "$bad_dir/dig" <<'BAD_DIG'
#!/usr/bin/env bash
exit 42
BAD_DIG
chmod +x "$bad_dir/dig"
status=0
PATH="$bad_dir:$PATH" reverse_dns_lookup 192.0.2.10 >/dev/null 2>&1 || status=$?
assert_status 42 "$status" "dig exit status is propagated"
rm -rf "$bad_dir"

# --- report -----------------------------------------------------------------

printf '1..%d\n' "$tests"
if [ "$failures" -ne 0 ]; then
    printf '# %d test(s) failed\n' "$failures" >&2
    exit 1
fi
