#!/usr/bin/env bash
# Exercise policy with actual libfido2 verifiers and OpenSSL-generated signatures.
set -euo pipefail
umask 077
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
export REAL_FIDO2_ASSERT REAL_FIDO2_CRED
REAL_FIDO2_ASSERT=$(command -v fido2-assert)
REAL_FIDO2_CRED=$(command -v fido2-cred)
scratch=$(mktemp -d "${TMPDIR:-/tmp}/yubikey-test.XXXXXXXX")
trap 'rm -rf -- "$scratch"' EXIT
export FAKE_STATE=$scratch/fake YUBIKEY_STORE=$scratch/store
unset YUBIKEY_DEVICE
mkdir -p "$FAKE_STATE/bin"
for tool in fido2-token fido2-cred fido2-assert; do
    ln -s "$root/tests/fake-tool" "$FAKE_STATE/bin/$tool"
done
export PATH="$FAKE_STATE/bin:$root/bin:$PATH"
openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-256 \
    -out "$FAKE_STATE/other.pem" 2>/dev/null
count=0

expect() {
    local expected=$1 label=$2 status=0
    shift 2
    "$@" > "$scratch/stdout" 2> "$scratch/stderr" || status=$?
    if [[ $status != "$expected" ]]; then
        printf 'FAIL: %s (expected %s, got %s)\n' "$label" "$expected" "$status" >&2
        cat "$scratch/stdout" "$scratch/stderr" >&2
        exit 1
    fi
    count=$((count + 1))
    printf 'ok %s - %s\n' "$count" "$label"
}

expect 0 'help' yubi-key help
expect 0 'empty local list' yubi-key list
[[ ! -s $scratch/stdout && ! -e $YUBIKEY_STORE ]]
expect 1 'missing name' yubi-check missing
expect 1 'path traversal rejected' yubi-key create ../escape
expect 1 'bad option rejected' yubi-key --unknown
expect 1 'no connected device' env FAKE_MODE=no-device yubi-key create absent
expect 1 'ambiguous device selection' env FAKE_MODE=many-devices yubi-key create ambiguous

expect 0 'resident creation with real self-attestation verification' yubi-key create example
[[ -f $YUBIKEY_STORE/example/cred && -f $YUBIKEY_STORE/example/rp-id ]]
[[ $(stat -c %a "$YUBIKEY_STORE/example") == 700 ]]
[[ $(stat -c %a "$YUBIKEY_STORE/example/cred") == 600 ]]
grep -qx 'fido2-cred -M -v -r -c 3 /dev/fake-key' "$FAKE_STATE/calls"
grep -qx 'fido2-cred -V -v -c 3' "$FAKE_STATE/calls"
[[ $(wc -l < "$YUBIKEY_STORE/example/cred") == 5 ]]
cp "$YUBIKEY_STORE/example/cred" "$scratch/original.cred"
expect 1 'duplicate name leaves existing credential untouched' yubi-key create example
cmp "$scratch/original.cred" "$YUBIKEY_STORE/example/cred"
expect 0 'show combined credential ID and public key' yubi-key show example
cmp "$scratch/original.cred" "$scratch/stdout"
expect 0 'local list contains name' yubi-key list
grep -qx example "$scratch/stdout"

expect 0 'correct signature with signed PIN and touch flags' yubi-check example
[[ ! -s $scratch/stdout ]]
grep -qx "fido2-assert -V -v -p $YUBIKEY_STORE/example/cred" "$FAKE_STATE/calls"
expect 1 'old valid assertion rejected against fresh challenge' env FAKE_MODE=replay yubi-check example
expect 1 'valid signature from wrong key rejected' env FAKE_MODE=wrong-key yubi-check example
expect 1 'valid signature without touch rejected' env FAKE_MODE=no-touch yubi-check example
expect 1 'valid signature without PIN verification rejected' env FAKE_MODE=no-pin yubi-check example
expect 1 'valid signature without either flag rejected' env FAKE_MODE=no-flags yubi-check example
expect 1 'incorrect signed application hash rejected' env FAKE_MODE=wrong-rp-hash yubi-check example
expect 1 'incorrect returned application ID rejected' env FAKE_MODE=wrong-rp-echo yubi-check example
expect 1 'extra assertion output rejected' env FAKE_MODE=extra-output yubi-check example
expect 1 'valid response followed by device error still fails' env FAKE_MODE=get-fails-after-output yubi-check example
expect 0 'subsequent valid authentication works' yubi-key check example
[[ $(sort -u "$FAKE_STATE/challenges" | wc -l) == "$(wc -l < "$FAKE_STATE/challenges")" ]]

expect 1 'registration with weaker protection rejected' env FAKE_MODE=bad-policy yubi-key create weak
[[ ! -e $YUBIKEY_STORE/weak ]]
expect 1 'registration error after output is propagated' env FAKE_MODE=make-fails-after-output yubi-key create partial
[[ ! -e $YUBIKEY_STORE/partial ]]
[[ -z $(find "$YUBIKEY_STORE" -maxdepth 1 -name '.new.*' -print -quit) ]]

expect 0 'second independently named credential' yubi-key create other
expect 0 'second named credential verifies' yubi-check other
cp "$YUBIKEY_STORE/other/cred" "$YUBIKEY_STORE/example/cred"
expect 1 'credential ID for another application rejected' yubi-check example
cp "$scratch/original.cred" "$YUBIKEY_STORE/example/cred"
expect 0 'explicit device overrides ambiguous enumeration' env FAKE_MODE=many-devices \
    yubi-key --device /dev/fake-key check example
expect 0 'explicit store option' yubi-key --store "$YUBIKEY_STORE" list
expect 0 'device list' yubi-key devices
expect 0 'resident application listing' yubi-key on-device
expect 0 'resident credential listing' yubi-key on-device example.bash-yubikey.invalid

expect 1 'failed device deletion retains public record' env FAKE_MODE=delete-fails yubi-key delete example
[[ -f $YUBIKEY_STORE/example/cred ]]
expect 0 'delete removes only the selected credential' yubi-key delete example
[[ ! -e $YUBIKEY_STORE/example && -f $YUBIKEY_STORE/other/cred ]]
[[ ! -e $FAKE_STATE/device/example.bash-yubikey.invalid/id ]]
expect 1 'deleted credential cannot be checked' yubi-check example
expect 0 'forget is local only' yubi-key forget other
[[ ! -e $YUBIKEY_STORE/other && -f $FAKE_STATE/device/other.bash-yubikey.invalid/id ]]

printf '\n%s tests passed; no physical YubiKey was used.\n' "$count"
