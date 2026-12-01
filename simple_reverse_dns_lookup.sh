#!/usr/bin/env bash
#
# simple_reverse_dns_lookup.sh -- resolve IPv4/IPv6 addresses to PTR hostnames.
#
# Design notes:
#
#   * We shell out to `dig` rather than re-implementing DNS in bash. A reverse
#     lookup needs PTR records, and every resolver on a Unix box already knows
#     how to do that. Reimplementing DNS is the wrong use of a shell script.
#   * `dig` is not coreutils, but it is the tool the brief names, so it is the
#     tool we use. To keep the tests runnable without a network we never call
#     `dig` directly from the tests; instead we inject a `dig` replacement on
#     PATH. That keeps the library honest (it really does run `dig`) while the
#     test suite stays deterministic and offline.
#   * The library never treats a failed lookup as an error. A missing PTR record
#     is a normal answer for most of the IPv4 space, so `reverse_dns_lookup`
#     prints whatever the resolver returned and reports success. Only a broken
#     invocation (bad arguments, missing `dig`) is a failure.

set -euo pipefail

# reverse_dns_lookup <address>
#
# Print the PTR hostname(s) registered for <address>, one per line, in the
# order the resolver returned them. The argument may be an IPv4 address, an
# IPv6 address, or a name that `dig -x` will accept (dig handles the reversal).
#
# Exit status is 0 when `dig` ran and produced output, 1 when the argument is
# missing, and whatever `dig` returned otherwise. A name with no PTR record
# yields no output and exit status 0, because "no record" is an answer.
reverse_dns_lookup() {
    if [ "$#" -ne 1 ]; then
        printf 'reverse_dns_lookup: expected exactly 1 argument, got %d\n' "$#" >&2
        return 1
    fi

    local address="$1"
    if [ -z "$address" ]; then
        printf 'reverse_dns_lookup: address must not be empty\n' >&2
        return 1
    fi

    # `+short` prints only the PTR target, one per line. Without it we would
    # have to parse the answer section ourselves, which is exactly the kind of
    # fragile text munging a shell library should avoid.
    dig +short -x "$address"
}

# reverse_dns_lookup_first <address>
#
# Convenience wrapper that prints only the first PTR hostname, or nothing when
# there is no PTR record. Useful when a caller wants a single value and does not
# care that a host may legitimately have several names.
#
# Exit status mirrors reverse_dns_lookup.
reverse_dns_lookup_first() {
    local output
    output="$(reverse_dns_lookup "$@")" || return $?

    # `head -n 1` on an empty string prints an empty line; guard so that a
    # missing PTR record produces no output at all rather than a blank line.
    if [ -n "$output" ]; then
        printf '%s\n' "${output%%$'\n'*}"
    fi
}

# When sourced, do nothing else. When executed, behave like a tiny CLI so the
# script is useful on its own as well as importable.
if [ "${BASH_SOURCE[0]}" = "$0" ]; then
    if [ "$#" -eq 0 ]; then
        printf 'usage: %s <address>\n' "$0" >&2
        exit 2
    fi
    reverse_dns_lookup_first "$1"
fi
