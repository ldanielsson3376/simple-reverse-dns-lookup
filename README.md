# simple-reverse-dns-lookup

Resolve an IP address to its registered PTR hostname using `dig`.

```bash
. ./simple_reverse_dns_lookup.sh

# All PTR names for an address, one per line.
reverse_dns_lookup 8.8.8.8
# dns.google.

# Just the first name, or nothing when the address has no PTR record.
reverse_dns_lookup_first 8.8.8.8
# dns.google.
```

The script is also runnable on its own:

```bash
./simple_reverse_dns_lookup.sh 8.8.8.8
```

## Why this exists

A reverse lookup is one `dig -x` away, but the interesting part is what happens
when there is no answer. Most of the IPv4 space has no PTR record, and a resolver
reports that as an empty answer with a zero exit status. Code that treats an
empty string as "failure" ends up logging spurious errors for the common case.

This library therefore treats a missing PTR record as a normal, successful
answer: `reverse_dns_lookup` prints nothing and exits 0. Only a genuinely broken
invocation — a missing argument, an empty address, or `dig` itself failing —
returns non-zero.

The trade-off is that the library does not try to classify resolver errors for
you. If you need to distinguish NXDOMAIN from a timeout, call `dig` yourself and
read its exit status; wrapping that decision here would mean guessing at policy
that belongs to the caller.

## The awkward edge

`dig +short -x` accepts an address and performs the in-addr.arpa / ip6.arpa
reversal for you. That means a *name* passed to `reverse_dns_lookup` is not
rejected — `dig` will happily look up `-x` for it and return whatever it finds.
The library does not validate that the argument is an IP address, because doing
so correctly for every address family is more code than the feature is worth.
Pass it an address and it does the right thing; pass it something else and you
are talking to `dig` directly.

## API

`reverse_dns_lookup <address>` — print every PTR hostname for `address`, one per
line, in resolver order. Exits 0 on a successful lookup (including an empty
answer), 1 on a bad argument list or empty address, and otherwise propagates
`dig`'s exit status.

`reverse_dns_lookup_first <address>` — print only the first PTR hostname, or
nothing when there is no record. Exits the same way as `reverse_dns_lookup`.

## Testing

The test suite runs offline. It puts a fake `dig` on `PATH` that answers from a
small table, so the assertions cover argument handling, multi-record output, the
empty-answer case, and exit-status propagation without depending on the network.

```bash
bash test_simple_reverse_dns_lookup.sh
```
