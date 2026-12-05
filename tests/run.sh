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

device_record() {
    local digest
    digest=$(printf '%s' "bash-yubikey:$1" | sha256sum)
    printf '%s/device/%s' "$FAKE_STATE" "${digest%% *}"
}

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
expect 1 'empty name rejected' yubi-key create ''
expect 1 'newline in name rejected' yubi-key create $'bad\nname'
expect 1 'tab in name rejected' yubi-key create $'bad\tname'
expect 1 'missing display-name value rejected' yubi-key create example --display-name
expect 1 'empty display-name value rejected' yubi-key create example --display-name ''
expect 1 'newline in display name rejected' yubi-key create example --display-name $'Axel\nUhl'
expect 1 'bad option rejected' yubi-key --unknown
expect 1 'no connected device' env FAKE_MODE=no-device yubi-key create absent
expect 1 'ambiguous device selection' env FAKE_MODE=many-devices yubi-key create ambiguous

expect 0 'resident creation with real self-attestation verification' yubi-key create example
example_record=$YUBIKEY_STORE/key-example
other_record=$YUBIKEY_STORE/key-other
[[ -f $example_record/cred && -f $example_record/rp-id && -f $example_record/name && -f $example_record/user-id ]]
[[ $(stat -c %a "$example_record") == 700 ]]
[[ $(stat -c %a "$example_record/cred") == 600 ]]
grep -qx 'fido2-cred -M -v -r -c 3 /dev/fake-key' "$FAKE_STATE/calls"
grep -qx 'fido2-cred -V -v -c 3' "$FAKE_STATE/calls"
[[ $(wc -l < "$example_record/cred") == 5 ]]
cp "$example_record/cred" "$scratch/original.cred"
expect 1 'duplicate name leaves existing credential untouched' yubi-key create example
cmp "$scratch/original.cred" "$example_record/cred"
expect 0 'show combined credential ID and public key' yubi-key show example
cmp "$scratch/original.cred" "$scratch/stdout"
expect 0 'local list contains name' yubi-key list
grep -qx example "$scratch/stdout"

expect 0 'correct signature with signed PIN and touch flags' yubi-check example
[[ ! -s $scratch/stdout ]]
grep -qx "fido2-assert -V -v -p $example_record/cred" "$FAKE_STATE/calls"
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
[[ ! -e $YUBIKEY_STORE/key-weak ]]
expect 1 'registration error after output is propagated' env FAKE_MODE=make-fails-after-output yubi-key create partial
[[ ! -e $YUBIKEY_STORE/key-partial ]]
[[ -z $(find "$YUBIKEY_STORE" -maxdepth 1 -name '.new.*' -print -quit) ]]

expect 0 'second independently named credential' yubi-key create other
expect 0 'second named credential verifies' yubi-check other
cp "$other_record/cred" "$example_record/cred"
expect 1 'credential ID for another application rejected' yubi-check example
cp "$scratch/original.cred" "$example_record/cred"
printf 'other\n' > "$example_record/name"
expect 1 'mismatched name metadata rejected' yubi-check example
printf 'example\n' > "$example_record/name"
expect 0 'explicit device overrides ambiguous enumeration' env FAKE_MODE=many-devices \
    yubi-key --device /dev/fake-key check example
expect 0 'explicit store option' yubi-key --store "$YUBIKEY_STORE" list
expect 0 'device list' yubi-key devices
expect 0 'resident application listing' yubi-key on-device
expect 0 'resident credential listing' yubi-key on-device bash-yubikey:example

friendly="Axel's Test / Laptop 🔑"
friendly_record=$YUBIKEY_STORE/"key-Axel's Test %2F Laptop 🔑"
expect 0 'spaces, apostrophe, slash and Unicode name' yubi-key create "$friendly"
[[ -f $friendly_record/cred && $(cat "$friendly_record/name") == "$friendly" ]]
[[ $(cat "$friendly_record/rp-id") == "bash-yubikey:$friendly" ]]
[[ $(cat "$(device_record "$friendly")/name") == "$friendly" ]]
expect 0 'friendly name authenticates' yubi-check "$friendly"
expect 1 'duplicate friendly name rejected' yubi-key create "$friendly"
expect 0 'list preserves the full friendly name' yubi-key list
grep -Fxq "$friendly" "$scratch/stdout"

expect 0 'path-like name stays inside the store' yubi-key create ../escape
[[ -f $YUBIKEY_STORE/key-..%2Fescape/cred && ! -e $scratch/escape ]]
expect 0 'path-like name authenticates' yubi-check ../escape
expect 0 'literal percent escape is a distinct name' yubi-key create ..%2Fescape
[[ -f $YUBIKEY_STORE/key-..%252Fescape/cred ]]
expect 0 'literal percent name authenticates separately' yubi-check ..%2Fescape

# The command-looking text must remain data throughout creation and completion.
literal_name="\$(touch $scratch/executed); * [x]"
expect 0 'shell metacharacters are kept as literal name data' yubi-key create "$literal_name"
expect 0 'literal metacharacter name authenticates' yubi-check "$literal_name"
[[ ! -e $scratch/executed ]]

expect 0 'creation with a separate display name' yubi-key create display-test --display-name 'Axel Uhl'
display_record=$YUBIKEY_STORE/key-display-test
[[ $(cat "$display_record/display-name") == 'Axel Uhl' ]]
[[ $(cat "$(device_record display-test)/display-name") == 'Axel Uhl' ]]
[[ $(cat "$(device_record display-test)/name") == display-test ]]
cp "$display_record/cred" "$scratch/display.cred"
expect 0 'credential still authenticates after metadata update' yubi-check display-test
expect 0 'set a display name on an existing credential' yubi-key set-display-name display-test 'Dr. Axel Uhl'
[[ $(cat "$display_record/display-name") == 'Dr. Axel Uhl' ]]
cmp "$scratch/display.cred" "$display_record/cred"
expect 0 'device listing shows the display name' yubi-key on-device bash-yubikey:display-test
grep -Fq ' "Dr. Axel Uhl" ' "$scratch/stdout"
expect 1 'failed metadata update preserves previous local value' env FAKE_MODE=update-fails \
    yubi-key set-display-name display-test 'Failed update'
[[ $(cat "$display_record/display-name") == 'Dr. Axel Uhl' ]]
[[ $(cat "$(device_record display-test)/display-name") == 'Dr. Axel Uhl' ]]
[[ -z $(find "$display_record" -maxdepth 1 -name '.metadata.*' -print -quit) ]]

# Recover a pre-feature record's user ID, even with a different credential first
# in the enumeration and spaces in the current display name.
rm "$display_record/user-id"
expect 0 'recover older user metadata by exact credential ID' env FAKE_MODE=list-decoy \
    yubi-key set-display-name display-test 'Recovered display name'
cmp "$display_record/user-id" "$(device_record display-test)/user-id"
expect 0 'recovered credential still authenticates' yubi-check display-test
expect 1 'failed creation metadata step retains enrolled credential' env FAKE_MODE=update-fails \
    yubi-key create pending-display --display-name 'Axel Uhl'
[[ -f $YUBIKEY_STORE/key-pending-display/cred && ! -e $YUBIKEY_STORE/key-pending-display/display-name ]]
expect 0 'credential from partial setup remains usable' yubi-check pending-display
expect 0 'retry the failed metadata step without re-enrollment' yubi-key set-display-name pending-display 'Axel Uhl'
expect 0 'delete a credential with optional metadata files' yubi-key delete display-test
[[ ! -e $display_record ]]

for edge_name in . .. '-option' '  padded name  ' 'back\slash'; do
    expect 0 "create literal name: $edge_name" yubi-key create "$edge_name"
    expect 0 "check literal name: $edge_name" yubi-check "$edge_name"
    expect 0 "forget literal name: $edge_name" yubi-key forget "$edge_name"
done

source "$root/completions/yubi-key.bash"
COMP_WORDS=(yubi-key create New --dis); COMP_CWORD=3
_yubi_key_complete
expect 0 'complete create display-name option' test "${COMPREPLY[0]}" = --display-name
COMP_WORDS=(yubi-key set-display-name pend); COMP_CWORD=2
_yubi_key_complete
expect 0 'complete existing name for display-name update' test "${COMPREPLY[0]}" = pending-display
COMP_WORDS=(yubi-key check Ax); COMP_CWORD=2
_yubi_key_complete
expect 0 'completion returns one entire friendly name' test "${#COMPREPLY[@]}" -eq 1
printf -v quoted_friendly '%q' "$friendly"
[[ ${COMPREPLY[0]} == "$quoted_friendly" ]]
COMP_WORDS=(yubi-check '"Axel'"'"'s Test / L'); COMP_CWORD=1
_yubi_check_complete
expect 0 'completion matches an open quoted name' test "${COMPREPLY[0]}" = "$friendly"
COMP_WORDS=(yubi-check 'Axel\'"'"'s\ Test\ /\ L'); COMP_CWORD=1
_yubi_check_complete
expect 0 'completion matches a backslash-escaped name' test "${COMPREPLY[0]}" = "$quoted_friendly"
COMP_WORDS=(yubi-check '$('); COMP_CWORD=1
_yubi_check_complete
printf -v quoted_literal '%q' "$literal_name"
expect 0 'completion treats command substitutions literally' test "${COMPREPLY[0]}" = "$quoted_literal"
[[ ! -e $scratch/executed ]]
expect 0 'delete a friendly-named credential' yubi-key delete "$friendly"
[[ ! -e $friendly_record ]]

expect 1 'failed device deletion retains public record' env FAKE_MODE=delete-fails yubi-key delete example
[[ -f $example_record/cred ]]
expect 0 'delete removes only the selected credential' yubi-key delete example
[[ ! -e $example_record && -f $other_record/cred ]]
[[ ! -e $(device_record example)/id ]]
expect 1 'deleted credential cannot be checked' yubi-check example
expect 0 'forget is local only' yubi-key forget other
[[ ! -e $other_record && -f $(device_record other)/id ]]

printf '\n%s tests passed; no physical YubiKey was used.\n' "$count"
