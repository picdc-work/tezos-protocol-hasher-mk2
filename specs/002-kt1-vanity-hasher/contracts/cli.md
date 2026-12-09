# CLI Contract: `octez-vanity-kt1`

**Feature**: `specs/002-kt1-vanity-hasher` | **Date**: 2026-12-09

A second executable of the `octez-vanity-gpu` package (research R7). Standard output carries **only** match lines in search mode, or the requested result in the other modes. Everything else goes to standard error. Options shared with `octez-vanity-gpu` have the meaning given in `specs/001-gpu-protocol-hasher/contracts/cli.md`; `octez-vanity-gpu` itself is unchanged (FR-012).

## Search (default mode)

```
octez-vanity-kt1 [OPTIONS] NAME [SEED]
```

| Argument / option | Meaning | Default |
|---|---|---|
| `NAME` | Target, 1 to 9 base58 characters, matched from the 4th character of the address. | required |
| `SEED` | Non-negative integer that selects the starting chunk (as 001). Unrelated to the protocol seed text. | start at chunk 0 |
| `--text TEXT` | Fixed text placed before the 16 digits in the seed. Taken byte for byte from the argument (mind trailing spaces in shell quoting). | empty |
| `--index N` | Origination index of the contract, in `[0, 2^31)`. | 0 |
| `--case-sensitive` | Exact comparison instead of the case-insensitive one. | off |
| `--start CHUNK`, `--count CHUNKS`, `--instance I/N` | Range of the 16-digit space, as 001. | whole space |
| `--device D` (repeatable), `--cpu`, `--list-devices` | Device selection, as 001. | best GPU |
| `--max-matches K`, `--timeout SECONDS`, `--progress[=SECONDS]` | Stop conditions and progress, as 001. | — |

### Standard output

One line per match, flushed at once:

```
<36-char KT1 address> <16 digits> <OCaml string literal of the full seed>
```

Example (illustrative values):

```
KT1CLSTq3wW8k4o3hJeP6X8xmQZ1L2vnRcgT 0000000003142357 "Once upon a time, the stars of the night sky guided fate, and this is a recollection of those times. 0000000003142357"
```

The literal is `"` ^ `String.escaped seed` ^ `"`; pasted between the brackets of `Operation_hash.hash_string [ … ]`, it reproduces the seed exactly. The order of lines is not specified; the same digits never appear twice.

### Standard error

- Start-up summary: device(s); seed text length, seed length and layout case, with a warning when the seed needs more than one Blake2b block (spec edge case); index; target, case mode, number of prefilter intervals and expected candidates per match.
- After the first launches: `rate: <candidates/s>, estimated time per match: <duration>`.
- `progress …` and final `stopped …` lines exactly as 001, including the multi-device per-slice lines.

### Input errors (exit 2, nothing on stdout)

| Condition | Message (on stderr, prefixed by `error: `) |
|---|---|
| Name empty or longer than 9 characters | as 001 |
| Name with a non-base58 character | as 001 |
| No variant of the first character can follow `KT1` | `target "<name>": the 4th character of a KT1 address is one of 8-9, A-H, J-N, P-X; '<c>' cannot appear there` |
| `--index` outside `[0, 2^31)` | `--index <n>: expected an integer in [0, 2147483647]` |
| Range, instance, seed errors | as 001 |

## Verification

```
octez-vanity-kt1 --verify SEED [--index N]
```

`SEED` is the full seed, byte for byte (no digits are appended; `--text` is ignored). Prints two lines on stdout, computed with the digestif path (research R6):

```
<51-char operation hash, base58 "o…">
<36-char KT1 address>
```

Example: `octez-vanity-kt1 --verify 'Drip, drip, drip.'` prints the operation hash of that string and `KT1TxqZ8QtKvLu3V3JH7Gx58n7Co8pgtpQU5`.

## Benchmark

```
octez-vanity-kt1 --bench SECONDS [--text TEXT] [--device D | --cpu]
```

Prints `<framework> <device name> <candidates/s>` per device, as 001, for a seed built from `TEXT` (default: 101 bytes, the length of the current CLST text).

## Exit status

As 001: 0 success (including `completed`, `max-matches`, `timeout`), 2 invalid input, 3 no device or device error, 130 interrupted.
