# M17-14 kernel-identity tests (sourced by tests/run.sh).
#
# uname(2) used to hand the guest the host's own release. Inside a rootfs that
# describes nothing the guest can act on, and on the target platform it is a
# device fingerprint (`-android14-11-...`, `-perf`). The two places a guest
# reads it — uname and /proc/version — must agree, because anything that
# cross-checks them (distro install scripts do) otherwise sees a contradiction.
echo "== M17-14: kernel identity =="

UR=$(mktemp -d)
out=$(run -t dtest -r "$UR" uname / 2>&1)
check "uname rc" 0 $?
check_contains "release is the fixed identity, not the host's" \
    "rel=6.1.0-chroot-ng" "$out"
check_contains "version string is fixed too" "ver=#1 SMP chroot-ng" "$out"
check_contains "sysname and machine describe the guest ABI" \
    "sys=Linux" "$out"
check_contains "machine is aarch64" "mach=aarch64" "$out"
# By default nodename stays the host's; --hostname opts into an override.
check_contains "nodename stays the host's" "node_kept=1" "$out"
# The host release must not appear anywhere in what the guest was told.
check_absent "the host release does not leak through uname" \
    "$(uname -r 2>/dev/null || echo IMPOSSIBLE)" "$out"
# ...including past the terminator. Each field is 65 bytes and the kernel
# NUL-pads its own, so writing a shorter identity over a longer one leaves the
# host's tail sitting there, readable by anything that walks the whole array
# rather than stopping at the NUL. That tail is the device fingerprint.
check_contains "no host bytes survive past a faked field's terminator" \
    "tail_dirty=0" "$out"

vout=$(run -t dtest -r "$UR" open /proc/version 2>&1)
check_contains "/proc/version repeats the same release" \
    "Linux version 6.1.0-chroot-ng" "$vout"
check_contains "...and the same version string" "#1 SMP chroot-ng" "$vout"
check_absent "the host release does not leak through /proc/version" \
    "$(uname -r 2>/dev/null || echo IMPOSSIBLE)" "$vout"

# ...and named against a /proc dirfd, which is the other way a program spells
# it. The dirfd-relative pre-filter lists the names worth resolving and omitted
# this one, so the open fell through to the host file: uname said
# 6.1.0-chroot-ng while openat(dirfd, "version") returned the host's real
# kernel, its build host and its compiler — the exact contradiction faking both
# of them exists to avoid, plus a device fingerprint.
vout=$(run -t dtest -r "$UR" atrel /proc version 2>&1)
check_contains "a dirfd-relative /proc/version is synthesized too" \
    "Linux version 6.1.0-chroot-ng" "$vout"
check_absent "...and leaks no host release either" \
    "$(uname -r 2>/dev/null || echo IMPOSSIBLE)" "$vout"

hout=$(run --hostname chroot-ng-test -t dtest -r "$UR" uname / 2>&1)
check "hostname option rc" 0 $?
check_contains "hostname option overrides nodename" \
    "node=chroot-ng-test" "$hout"
check_contains "hostname option clears the nodename tail" \
    "tail_dirty=0" "$hout"

hout=$(run --hostname=chroot-ng-equals -t dtest -r "$UR" uname / 2>&1)
check "hostname equals option rc" 0 $?
check_contains "hostname equals form overrides nodename" \
    "node=chroot-ng-equals" "$hout"

max_hostname=$(printf 'x%.0s' $(seq 1 64))
hout=$(run --hostname="$max_hostname" -t dtest -r "$UR" uname / 2>&1)
check "64-byte hostname rc" 0 $?
check_contains "64-byte hostname is preserved" "node=$max_hostname" "$hout"

if hout=$(run --hostname= -t dtest -r "$UR" uname / 2>&1); then
    hrc=0
else
    hrc=$?
fi
check "empty hostname is rejected" 2 "$hrc"
check_contains "empty hostname diagnostic" \
    "--hostname must not be empty" "$hout"

long_hostname=$(printf 'x%.0s' $(seq 1 65))
if hout=$(run --hostname="$long_hostname" -t dtest -r "$UR" uname / 2>&1); then
    hrc=0
else
    hrc=$?
fi
check "overlong hostname is rejected" 2 "$hrc"
check_contains "overlong hostname diagnostic" \
    "--hostname must be at most 64 bytes" "$hout"

bad_hostname=$(printf 'bad\n127.0.0.1')
if hout=$(run --hostname="$bad_hostname" -t dtest -r "$UR" uname / 2>&1); then
    hrc=0
else
    hrc=$?
fi
check "hostname rejects hosts-file delimiters" 2 "$hrc"
check_contains "invalid hostname diagnostic" \
    "may contain only ASCII letters, digits" "$hout"

# /etc/hosts is changed only for a normal rootfs run with --hostname, and
# repeated starts must not accumulate the same alias.
HOSTS_ROOT=$(mktemp -d)
mkdir -p "$HOSTS_ROOT/etc"
printf '127.0.0.1 localhost\n' >"$HOSTS_ROOT/etc/hosts"
if guest_cc_report "$HOSTS_ROOT/hostname-guest" tests/guests/hello.c; then
    cng_dyn_binds
    hosts_run() {
        if [ -n "$1" ]; then
            # shellcheck disable=SC2086
            run --hostname="$1" -R $GUEST_DYN_L $GUEST_DYN_BINDS \
                "$HOSTS_ROOT" /hostname-guest
        else
            # shellcheck disable=SC2086
            run -R $GUEST_DYN_L $GUEST_DYN_BINDS "$HOSTS_ROOT" \
                /hostname-guest
        fi
    }

    before=$(cat "$HOSTS_ROOT/etc/hosts")
    hout=$(hosts_run "" 2>&1); hrc=$?
    check "guest without --hostname runs" 42 "$hrc"
    check "hosts file stays unchanged without --hostname" "$before" \
        "$(cat "$HOSTS_ROOT/etc/hosts")"

    hout=$(hosts_run cng-ng-test 2>&1); hrc=$?
    check "guest with --hostname runs" 42 "$hrc"
    expected_hosts=$(printf '127.0.0.1 localhost\n127.0.1.1 cng-ng-test')
    check "hostname is added to rootfs hosts" "$expected_hosts" \
        "$(cat "$HOSTS_ROOT/etc/hosts")"

    hout=$(hosts_run cng-ng-test 2>&1); hrc=$?
    check "repeated hostname guest run succeeds" 42 "$hrc"
    check "repeated run does not duplicate hosts alias" "$expected_hosts" \
        "$(cat "$HOSTS_ROOT/etc/hosts")"
fi
rm -rf "$HOSTS_ROOT"
rm -rf "$UR"
