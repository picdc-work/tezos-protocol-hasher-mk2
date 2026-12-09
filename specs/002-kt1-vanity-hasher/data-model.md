# Data Model: GPU Vanity Search for Protocol-Originated KT1 Addresses

**Feature**: `specs/002-kt1-vanity-hasher` | **Date**: 2026-12-09

Entities shared with feature 001 (nonce, chunk, search range, device, stop reason) keep their definitions from `specs/001-gpu-protocol-hasher/data-model.md`. This document lists what is new or generalised.

## Message layout (generalised from 001's Dump)

The bytes whose Blake2b-256 digest is searched, with 16 decimal digits at a fixed offset.

| Field | Meaning | Rule |
|---|---|---|
| `data` | The bytes, with the digits set to any value | — |
| `length` (L) | `Bytes.length data` | ≥ 16 |
| `digits_offset` (d) | Offset of the 16 digits | `0 ≤ d ≤ L − 16` |
| `suffix` | `L − d − 16`: bytes after the digits | 4 for a protocol dump, 0 for a seed |
| `final_block_length` (F) | `((L − 1) mod 128) + 1` | — |
| `final_block_offset` | `L − F` | — |
| `layout_case` | A if `F ≥ 16 + suffix`; B if `F ≥ 2 + suffix`; else C | research R2 |
| `base_offset`, `base_state` | First block containing a digit, and the Blake2b-256 chaining value after every block before it | as 001 |

**Dump** (001) = a layout loaded from a file and validated to end with `(* Vanity nonce: <16 digits> *)\n`, with `d = L − 20`. Its fields and behaviour are unchanged.

**Seed layout** = a layout built from a fixed text `T`: `data = T ‖ "0000000000000000"`, `d = |T|`, suffix 0.

## Seed

| Field | Meaning | Rule |
|---|---|---|
| `text` (T) | Fixed text given by the user | Any bytes; empty by default |
| `digits` | 16 decimal digits, the 001 nonce | `0000000000000000 … 9999999999999999` |
| `bytes` | `T ‖ digits` | — |
| `literal` | `"` ^ `String.escaped bytes` ^ `"` | Pasted as is into OCaml source, it denotes exactly `bytes` (R8) |

Cost per candidate: see research R2 (two compressions in case A, which holds for `|T| ≤ 112`).

## Origination index

| Field | Rule |
|---|---|
| `index` | Integer in `0 … 2^31 − 1` (OCaml `int32`, non-negative). Default 0. |
| `word` | 64-bit little-endian word 4 of the 36-byte origination nonce: the index's 4 big-endian bytes in the low 32 bits |

## Origination nonce

36 bytes: `Blake2b-256(seed bytes)` (32 bytes, the operation hash) followed by the index as 4 big-endian bytes. Never materialised on the device; the kernel feeds the 4 digest words and the index word directly to the second compression.

## Address kind

Parameters of a base58check address family, used by the target.

| Field | Protocol hash (001) | KT1 address (002) |
|---|---|---|
| `version` | `\002\170` | `\002\090\121` |
| `payload_bytes` | 32 | 20 |
| `encoded_length` | 51 | 36 |
| `name_position` (0-based) | 2 | 3 |
| `key` | `top64` = `0x02aa ‖ digest[0..5]` | `be64(digest[0..7]) xor 2^63` (R4) |
| `key_space` | 2^48 | 2^64 |
| Fixed leading characters | `P`, then a 2nd character set by the digest (not chosen) | `KT1`, 4th character in `8 … X` |

## KT1 target

| Field | Meaning | Rule |
|---|---|---|
| `name` | Characters to find from the 4th position | 1 to 9 base58 characters (lower-cased in insensitive mode, as 001) |
| `case_mode` | `Insensitive` (default) or `Sensitive` | — |
| `kind` | KT1 address kind | — |
| `intervals` | Sorted, disjoint key intervals; every matching address has its key in one of them | Computed from `kind` and the name variants (R4) |
| `expected_rate` | Candidates per prefilter hit: `key_space / covered` | Shown at start-up (FR-011) |

Validation: a name with a non-base58 character is refused (001 message). A name none of whose first-character variants can be the 4th character of a KT1 address is refused with the list of possible characters (FR-005); equivalently, its interval set is empty.

## Match

| Field | Meaning |
|---|---|
| `address` | 36-character KT1 address, computed on the host (R6) |
| `digits` | The 16 digits of the seed |
| `literal` | The full seed as an OCaml string literal |

A device hit becomes a match only if the host address satisfies the target's exact rule: `address[3 .. 3+len)` equals the name (lower-cased in insensitive mode).

## Search problem (driver abstraction, R9)

What the shared search loop needs from each executable:

| Field | Protocol hash | KT1 |
|---|---|---|
| `describe` | device, dump, layout case, target | device, seed text length and layout case, index, target |
| `prepare` | `Device_search.prepare` with the protocol kernels | same, with the KT1 kernels and the index word |
| `confirm : nonce -> string option` | `Protocol_hash.of_digest (Dump.digest …)` checked by `Target.matches`; line `<hash> <digits>` | `Kt1_hash.address` checked by `Target.matches`; line `<address> <digits> <literal>` |

State transitions of a search (running → stopped with a reason) are unchanged from 001.
