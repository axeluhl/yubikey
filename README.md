# YubiKey for Bash

[![License: Apache 2.0](https://img.shields.io/badge/License-Apache%202.0-blue.svg)](LICENSE)

**Give your YubiKey credentials memorable names, then authenticate from a shell
with a PIN and a touch.**

```bash
yubi-key create work
yubi-check work          # exit 0 = authenticated; exit 1 = failed
```

Small, opinionated Bash scripts built on the `fido2-tools` command-line tools.
Everything runs locally, with no network service or Python environment to set up.

## Features

- **Human-friendly names:** create, list, inspect, check, and delete credentials
  using names with spaces, punctuation, and Unicode.
- **Stored on your YubiKey:** every credential is resident (discoverable), so it
  also appears in Yubico Authenticator's Passkeys view.
- **PIN and touch for authentication:** both are requested and checked in the
  cryptographically signed response.
- **Public keys on disk:** ordinary files let you choose which credentials your
  scripts trust; private keys remain bound to the YubiKey.
- **Fresh challenges in memory:** shell variables and pipes, with no challenge
  files to clean up.
- **Simple shell integration:** a single command returns success or failure.
- **Bash completion:** tab-complete commands, options, and saved credential names.

The cryptographic defaults are fixed: **es256**, the tools' default signing
algorithm, and **credProtect level 3**, which requires user verification whenever
the credential is used.

## Installation

You need Linux, Bash 4.4+, `fido2-tools`, OpenSSL, and ordinary Linux utilities
(including `flock` from util-linux). Your security key must support resident
FIDO2 credentials and credProtect level 3, as the YubiKey 5C NFC does.
Developed against libfido2 **1.14.0**.

On Debian or Ubuntu:

```bash
sudo apt install git fido2-tools openssl util-linux

git clone https://github.com/axeluhl/yubikey.git
cd yubikey
export PATH="$PWD/bin:$PATH"
```

To keep the commands available in new terminals, add the checkout's absolute
`bin` path to `PATH` in your shell configuration. No build or installation step
is needed for the scripts themselves.

### Bash completion

From the checkout, enable completion in your **current Bash session**:

```bash
source completions/yubi-key.bash
```

For **automatic loading in future Bash sessions**, install the `bash-completion`
package if needed (`sudo apt install bash-completion` on Debian/Ubuntu), then run
these commands from the checkout:

```bash
completion_dir="${XDG_DATA_HOME:-$HOME/.local/share}/bash-completion/completions"
mkdir -p "$completion_dir"
install -m 644 completions/yubi-key.bash "$completion_dir/yubi-key"
ln -sf yubi-key "$completion_dir/yubi-check"
```

Open a new Bash terminal with bash-completion enabled. Most Debian/Ubuntu desktop
setups load it from `.bashrc` already. Without the bash-completion package, you can
instead add `source /absolute/path/to/yubikey/completions/yubi-key.bash` to
`~/.bashrc`. Re-run the installation commands after updating the completion file.

Try these at the prompt (press the actual Tab key where `<Tab>` appears):

```text
yubi-key cr<Tab>           → yubi-key create
yubi-key --st<Tab>         → yubi-key --store
yubi-key check wo<Tab>     → yubi-key check work
yubi-check wo<Tab>         → yubi-check work
```

Credential-name completion reads the local store, honoring `YUBIKEY_STORE` and
`yubi-key --store DIRECTORY`. It does not prompt for a PIN or contact the key.
It suggests the original names for `check`, `show`, `delete`, `forget`,
`set-display-name`, and `yubi-check`, quoting spaces and shell metacharacters
when inserting a match. It also completes `create NAME --display-name`.
For example, after creating `"Axel's Test / Laptop 🔑"`, type `yubi-check Ax`
and press Tab to insert that name as one shell argument.
The `--store` option completes directories; `--device` completes `/dev/hidraw*`
device paths.

## Quick start

Connect your YubiKey over USB. It must already have its FIDO2 PIN set, for example
through Yubico Authenticator. This is the same security-key PIN you use with its
passkeys. Run from a terminal as your normal user with USB access; the underlying
tools prompt for the PIN directly.

```bash
yubi-key devices
yubi-key create work     # enter your PIN, then touch the flashing key
yubi-key list            # list locally registered names
yubi-key show work       # show the credential ID and public key

yubi-check work          # enter your PIN and touch again
echo "$?"                # 0 = verified; 1 = failure
```

Use the result in a script:

```bash
if yubi-check work; then
    echo 'Authenticated with the work credential.'
else
    echo 'Authentication failed.' >&2
    exit 1
fi
```

`yubi-key check NAME` and `yubi-check NAME` are equivalent. On success they write
nothing to standard output; prompts and diagnostics use the terminal/standard
error. Errors, missing credentials/devices, failed verification, and interrupted
operations return **1**. There is no automatic retry of a failed PIN.

### Friendly names

Names may contain spaces, punctuation (including `/`), and Unicode. Quote them
as ordinary shell arguments:

```bash
yubi-key create "Axel's Test / Laptop 🔑"
yubi-check "Axel's Test / Laptop 🔑"
yubi-key show "Axel's Test / Laptop 🔑"
```

Names are case-sensitive and kept exactly as entered, including leading/trailing
spaces. Creating an existing local name fails rather than replacing it. A name
must be nonempty and contain no control characters, such as tabs or newlines.
Its escaped filename component can occupy up to 251 bytes, leaving room for the
`key-` prefix within Linux's usual 255-byte filename limit.

### Display names on the device

A credential has two separate text fields:

- **User name** (`user.name`): the name you give `create`, such as `Work key`.
- **Display name** (`user.displayName`): an optional label, such as your full name.

The `on-device RP_ID` listing comes from `fido2-token`; the script wraps the
display name in double quotes so spaces within it clearly belong to one field:

```text
00: <credential-id> "Axel Uhl" <user-id> es256 uvreq
```

Embedded double quotes and backslashes are escaped as `\"` and `\\`. With the
basic `create NAME` command the display name is unset, so the listing shows
`(null)` without quotes. This is metadata and has no effect on authentication.

To supply a display name, or update one later:

```bash
yubi-key create "Work key" --display-name "Axel Uhl"
yubi-key set-display-name "Work key" "Dr. Axel Uhl"
yubi-key on-device 'bash-yubikey:Work key'
```

The display-name update preserves the local name, directory, application ID,
and key pair. It requires credential-update support on the authenticator, which
is available on the YubiKey 5C NFC with firmware 5.7 used for this project.

The supported `fido2-cred` version cannot set this field during creation, so the
optional flag performs a **second operation** through `fido2-token -Sc`. Expect
a second PIN prompt after enrollment. Updating metadata itself requires the PIN,
but not a touch. If the update fails, the enrolled credential and its local
record are retained; retry with `set-display-name` rather than creating it again.

Records created before display-name support lack a saved user ID. For those,
`set-display-name` first reads the ID from the device (one additional PIN prompt)
and saves it for subsequent updates. You do not need to recreate the credential.

## Commands

| Command | What it does |
| --- | --- |
| `yubi-key create NAME [--display-name TEXT]` | Create a resident credential, optionally with a display name. |
| `yubi-key set-display-name NAME TEXT` | Set the display name on an existing credential. |
| `yubi-check NAME` | Authenticate with PIN and touch; return 0 or 1. |
| `yubi-key list` | List the names in your local store. |
| `yubi-key show NAME` | Print a credential ID and public key. |
| `yubi-key delete NAME` | Delete the credential from the device and local store. |
| `yubi-key forget NAME` | Remove only the local record. |
| `yubi-key devices` | List connected authenticators and their device paths. |
| `yubi-key on-device [RP_ID]` | List resident applications, or an application's credentials. |
| `yubi-key help` | Show usage and configuration options. |

## What is stored where?

The default public-record directory is
`${XDG_DATA_HOME:-$HOME/.local/share}/yubikey`:

```text
yubikey/
  .lock              # serializes local changes
  key-work/
    name             # work
    cred             # credential ID, then PEM public key
    rp-id            # bash-yubikey:work
    user-id          # opaque user identifier (base64; not a private key)
    display-name     # optional: last display name set by these scripts
  key-Axel's Test %2F Laptop 🔑/
    name             # Axel's Test / Laptop 🔑
    cred
    rp-id
```

Directory names stay human-readable: only `/` becomes `%2F` and `%` becomes
`%25`. Spaces, quotes, and Unicode remain readable. The `key-` prefix makes names
such as `.` and `..` ordinary directories. Each directory also contains a plain
`name` file with the exact original name.

The private credential stays bound to the YubiKey. Each name consumes one
resident-credential slot and appears in Yubico Authenticator under its name and
the application identifier `bash-yubikey:<name>`. This identifier is called the
**relying-party ID**. It is a readable local namespace, not a browser domain or
a website that the scripts contact. No network access is needed.

You can copy a named record directory to another computer to trust the same
credential there. The public records contain no private keys or PINs, but their
**integrity matters**: they define which key is trusted. Newly created directories
and files are private to your user (`umask 077`).

Configuration (also useful when several physical keys are connected):

```bash
export YUBIKEY_DEVICE=/dev/hidraw1
export YUBIKEY_STORE="$HOME/my-yubikey-records"

# Or use options before the subcommand:
yubi-key --device /dev/hidraw1 --store "$HOME/my-yubikey-records" check work
```

Without an explicit device, the script selects the only connected authenticator;
zero or several devices is an error. USB device paths can change after replugging.

## Listing and removal

```bash
yubi-key list                       # local names; no key/PIN needed
yubi-key on-device                  # all resident relying parties; asks for PIN
yubi-key on-device 'bash-yubikey:work'

yubi-key delete work                # remove credential from key AND local store
yubi-key forget "Axel's Test / Laptop 🔑"  # remove ONLY its local trust record
```

`delete` first performs the same PIN-and-touch authentication as `check`. The
subsequent device-management command asks for the PIN **a second time**. If that
command fails, the local record is retained. `forget` needs no connected key.
Neither removal command asks for a separate confirmation.

If you already deleted a passkey in Yubico Authenticator, use `forget NAME` to
clean up its local record. You can also remove its corresponding `key-...`
directory manually; the readable name makes it easy to identify.

Device listing/management is distinct from authentication: reading public files
does not need a PIN or touch; device enumeration of credentials needs a PIN, but
does not normally require touch. `on-device` shows all applications, including
passkeys enrolled elsewhere. Named deletion uses the exact saved credential ID.

If enrollment is interrupted after the device has created a credential but before
the local record is published, it may still occupy a slot. Use `on-device` or
Yubico Authenticator to locate it. Existing experimental credentials made outside
this toolkit remain manageable through those tools.

## The authentication flow

In outline, `check` performs this operation:

```bash
challenge=$(openssl rand -base64 32)
assertion=$(
    printf '%s\n' "$challenge" "$rp_id" "$credential_id" |
        fido2-assert -G -v -p "$device"
)
# The script also checks the response's challenge and relying-party ID here.
printf '%s\n' "$assertion" | fido2-assert -V -v -p "$record/cred"
```

- **Freshness:** a new, unpredictable 32-byte value for each invocation. For this
  local protocol it serves directly as the tool's `clientDataHash` input. This is
  not a browser WebAuthn ceremony with a JSON client-data object.
- **No challenge files:** challenges and responses live in shell variables and
  travel through pipes. There are no temporary input/assertion files. Variables
  need not be exported into the environment. Only enrollment writes public
  records (via a staging directory, then rename).
- **Exact credential selection:** resident credentials can be used **with** a
  credential-ID allow-list. `-r` on `-G` means *discover credentials without an
  ID*; it is not required simply because the credential is resident. Sending the
  stored ID selects exactly the named credential, even if several exist under
  the same relying-party ID.
- **PIN and touch:** `-G -v -p` requests them; `-V -v -p` requires the corresponding
  flags in the signed response. Creation uses `-M -v -r -c 3` and verifies with
  `-V -v -c 3`. The scripts do not handle, store, or cache your PIN.
- **Challenge binding:** before signature verification, the script compares the
  returned challenge and application ID with the values it requested. Merely
  passing an arbitrary saved assertion to `-V` would also verify old signatures;
  that alone is not a fresh authentication.
- **No signature-counter dependency:** freshness comes from the checked random
  challenge. A counter is not proof that a device is unclonable and does not
  replace a fresh challenge.
- **No `-o` output files:** shell redirection avoids the non-truncating `-o`
  behavior in older versions of the tools.

The credential's level-3 policy enforces user verification on the authenticator;
it is **not** a permanent per-credential touch policy. These scripts request and
verify touch on every authentication. Other low-level clients can make different
presence requests. Also, a local script can request arbitrary relying-party IDs:
the browser's origin checks are not supplied by these command-line tools.

An `if yubi-check ...` condition provides an authentication decision to a trusted
program. It does not encrypt a file or prevent someone who can modify that
program/public-key store from bypassing the condition.

## Troubleshooting

- **No authenticator found:** check the USB connection and your distribution's
  security-key access rules. Start with `yubi-key devices`.
- **Multiple authenticators found:** select one with `--device PATH` or
  `YUBIKEY_DEVICE`; see the configuration examples above.
- **A controlling terminal is required:** run interactively so the tools can
  ask for the PIN. These commands are intended for a person at the keyboard.
- **No local record:** run `yubi-key list`, check `YUBIKEY_STORE`, or copy the
  credential's public-record directory from the computer where you enrolled it.

## Development and contributing

Issues and pull requests are welcome. Keep changes compatible with the documented
libfido2 version and run the tests before submitting a pull request. The test suite
additionally needs `make` and the `script` utility from util-linux.

```bash
make test
```

The tests use a simulated USB-facing command backed by a disposable OpenSSL
private key, with **real `fido2-assert -V` signature verification**. They exercise
freshness, wrong keys, signed PIN/touch flags, failure propagation, and local
record management. They do not enroll/delete credentials on a physical key.

For an interactive hardware smoke test:

```bash
yubi-key create smoke-test
yubi-check smoke-test
yubi-key delete smoke-test
```

Sources: [fido2-cred](https://developers.yubico.com/libfido2/Manuals/fido2-cred.html),
[fido2-assert](https://developers.yubico.com/libfido2/Manuals/fido2-assert.html),
[fido2-token](https://developers.yubico.com/libfido2/Manuals/fido2-token.html).
The installed manual is authoritative for your version's available options.

## License

Copyright 2026 Axel Uhl.

Licensed under the [Apache License, Version 2.0](LICENSE).
