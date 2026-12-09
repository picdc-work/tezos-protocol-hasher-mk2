# Research: GPU Vanity Search for Protocol-Originated KT1 Addresses

**Feature**: `specs/002-kt1-vanity-hasher` | **Date**: 2026-12-09

Sources: tezos/tezos at `1612fdcb3ea` (`src/proto_alpha/lib_protocol`, `src/lib_crypto/blake2B.ml`, `src/proto_alpha/lib_plugin/contract_services.ml`), and this repository at `28031aa`.

## R1 — The address function

**Decision**: For a seed `S` (bytes) and an index `i`:

```text
op      = Blake2b(S, digest 32 bytes, unkeyed)            -- Operation_hash.hash_string [S]
D       = Blake2b(op ‖ int32_be(i), digest 20 bytes)       -- Contract_hash.of_nonce, 36-byte input
address = base58( 0x02 0x5a 0x79 ‖ D ‖ SHA256(SHA256(0x025a79 ‖ D))[0..3] )
```

**Rationale**: `Origination_nonce.encoding` is `obj2 (req "operation" Operation_hash.encoding) (dft "index" int32 0l)`. In binary, `dft` is always written, so the encoding is 32 + 4 bytes. `Blake2B.hash_string` concatenates its list and digests the result in one call. The base58check checksum in `lib_crypto` is the double SHA-256, as in `Protocol_hash.of_digest` here.

**Checked**: a Python transcription of this formula gives the known liquidity baking address `KT1TxqZ8QtKvLu3V3JH7Gx58n7Co8pgtpQU5` (seed `"Drip, drip, drip."`), and bootstrap contracts 0 and 1 (`KT1QuofAgnsWffHzLA7D78rxytJruGHDe7XG`, `KT1CSKPf2jeLpMmrgKquN2bCjBTkAcAdRVDy`, seed `"Un festival de GADT."`), which appear in the tezos tree. For the current CLST seed (101 bytes, with a trailing space), it gives `KT1WCsbJx996ebZfutAitHYsZ8FUZFsTdaD7`. That address does not appear in the tezos tree; it must be confirmed against the protocol with the RPC of R10 before it becomes a test vector.

**Alternatives considered**: none; the protocol defines the function.

## R2 — Seed layout and layout cases

**Decision**: The seed is `T ‖ digits`, where `T` is the user's fixed text and `digits` is the 16-digit decimal nonce of feature 001, last in the seed (clarification of 2026-12-09). The search reuses the 001 nonce space unchanged: 10^8 chunks (8 launch digits), 10^6 threads per chunk (6 thread digits), 100 iterations per thread (2 loop digits).

The seed's Blake2b-256 is the same computation as the protocol dump's, with no suffix after the digits (the dump has 4 bytes, `" *)\n"`). With `L = |T| + 16` and `F = ((L-1) mod 128) + 1`, the 001 layout cases map as follows, with the thresholds lowered by the suffix length:

| Case (001 mode) | Dump, suffix 4 | Seed, suffix 0 | Text length `|T|` (L ≤ 256) |
|---|---|---|---|
| A: all 16 digits in the final block (`Kernel_a`) | F ≥ 20 | F ≥ 16 | 0…112 (one block), 128…240 |
| B, thread digits in the final block: host compresses the next-to-last block per chunk (`Host_penultimate`) | 12 ≤ F < 20 | 8 ≤ F < 16 | 120…127 |
| B, thread digits split: next-to-last block per thread (`Kernel_b`) | 6 ≤ F < 12 | 2 ≤ F < 8 | 114…119 |
| C: loop digits split, two compressions per candidate (`Kernel_c`) | F < 6 | F = 1 | 113 |

The pattern repeats every 128 bytes of text. The seed digest costs one compression per candidate in cases A and `Host_penultimate`, and is followed in every case by the contract-hash compression (R3).

**Rationale**: The 001 machinery (`Dump` layout fields, `Device_search` template/patch tables and modes, `Nonce_space`) depends only on the message bytes, the offset of the 16 digits and the length. Parameterising it by the message rather than by a dump file gives correct support for long seeds (spec edge case) at no extra design cost. The common case (`|T|` ≤ 112: the CLST text is 101 bytes) is case A on a single block, whose base state is the Blake2b IV.

**Implementation consequence**: split `Dump` into a file loader (validation of the `(* Vanity nonce: … *)` line, unchanged behaviour) and a message layout `Layout.t` built from `bytes` and `digits_offset`. `Dump.t` keeps its fields and is built from a `Layout.t` (or exposes one). The case thresholds become `16 + suffix` and `2 + suffix`; with suffix 4 they are exactly 20 and 6, so the protocol path is unchanged.

**Alternatives considered**:
- *Support only `|T|` ≤ 112 and refuse longer texts*: simpler, but the spec's edge case requires correct results with a warning, and the generalisation is mechanical.
- *Put the digits first, then the text*: puts the variable bytes in the first block and forces one compression per block of text for every candidate. Rejected.
- *Pad the text to align the digits*: changes the seed the user chose. Rejected.

## R3 — Kernel structure

**Decision**: Generate a second family of kernels, `kt1_a`, `kt1_b`, `kt1_c`, from `gen/gen_kernel.ml`. Each is the matching 001 kernel with a second stage appended after the seed's final compression:

1. Seed final block: as in 001, but only `s_0 … s_3` (the 32-byte digest) are computed from the final chaining value (the existing `~outs` parameter).
2. Contract hash: one compression with `h = IV ⊕ (0x01010014 in h0)` (20-byte digest), message words `m0…m3 = s_0…s_3`, `m4 = index word`, `m5…m15 = 0`, `t0 = 36`, `f0 = ~0`. Only output word 0 (digest bytes 0–7) is needed for the prefilter.
3. Prefilter on a 64-bit key derived from that word (R4), with the same interval binary search and hit buffer as 001.

The generator emits literal `0L` for message words 5–15, so the compiler can drop those additions. The stage-2 chaining value (`IV ⊕ 0x01010014` in word 0) and its `v8…v15` (`IV`, with `t0 = 36` and `f0 = ~0` folded) are 16 64-bit constants passed through an `int64 vector` (`h2`), read once per thread before the loop: Sarek mishandles large 64-bit literals (001 tasks, Sarek gotchas), which is why 001 passes the IV through `vinit`. The index word is a kernel argument (`int64`): bytes 32–35 of the 36-byte message are the index in big-endian order, so the little-endian word 4 is `b0 | b1 << 8 | b2 << 16 | b3 << 24` with `b0` the most significant byte of the index.

The existing `search_a/b/c` kernels are not changed (FR-012). The KT1 kernels get their own names, so the protocol path compiles the same code as before.

**Rationale**: The 001 generator already produces fully unrolled compressions on scalars, parameterised by input and output names. A second stage is one more `compress` call. Keeping the 32-word template, patch tables and loop structure identical reuses all host-side preparation.

**Expected throughput**: two compressions per candidate in case A. 001 measured 5.18·10^9/s for one compression (case A) and 2.41·10^9/s for two (case C). Stage 2 has 11 zero message words and constant inputs, so the target is about 2.5·10^9/s on the RTX 5070 Ti, above SC-003 (2·10^9/s). Long seeds (cases B and C) cost one more compression per thread or per candidate, as in 001.

**Alternatives considered**:
- *Write the digest of stage 1 to memory and run stage 2 in a second kernel*: doubles memory traffic and launches for no gain. Rejected.
- *Hand-written kernel rather than generated*: the 001 research (R3 of feature 001) showed the PTX path needs straight-line code. Rejected.

## R4 — Prefilter key and intervals

**Decision**: For KT1, the key is the first 8 bytes of the 20-byte digest read as a big-endian unsigned integer, with its top bit flipped (`key = be64(D[0..7]) xor 2^63`) so that signed 64-bit comparison on the device orders keys like unsigned integers. The target's intervals are computed on the 216-bit integer `N = 0x025a79 · 2^192 + D · 2^32 + checksum`: for each allowed name variant, the base58 interval of addresses `KT1 ‖ variant ‖ *` is mapped to `[(lo − P·2^192) >> 128, (hi − P·2^192) >> 128]`, clipped to `[0, 2^64)`, then shifted by `2^63`.

**Rationale**: The 001 key (`top64` of the 38-byte integer, i.e. the 16-bit version prefix and 48 digest bits) has one constant 16-bit part. For KT1, reusing that recipe would leave 40 digest bits (24-bit prefix). A 9-character name at positions 4–12 leaves 24 base58 characters, about 2^140.6 values of N, which is less than one unit of the 40-bit key (2^152), so most intervals would collapse to single key values and the prefilter would let through about 2^11 times more false hits than matches. With 64 digest bits, one key unit is 2^128 < 2^140.6, so intervals stay meaningful for every allowed name length. Hits are still re-checked on the host (FR-006).

**Implementation consequence**: `Target` is parameterised by an *address kind* record (version bytes, payload length, position of the name, key function). The protocol kind keeps the 001 key and must produce byte-identical intervals (regression test); the contract kind uses the key above. `expected_rate` becomes `2^64 / covered` for the contract kind.

**Alternatives considered**: reuse 001's key unchanged (rejected above); a 128-bit key (unneeded, doubles compare cost).

## R5 — Reachable characters at position 4

**Decision**: Compute the characters that can follow `KT1` from the bounds of `N`: `N_min = 0x025a79 · 2^192` and `N_max = N_min + 2^192 − 1`. Their base58 encodings start with `KT18` and `KT1X`, so every character from `8` to `X` in alphabet order (`8 9 A B C D E F G H J K L M N P Q R S T U V W X`, 23 characters) is reachable. The target is refused if none of the variants of its first character is in that set (FR-005); the error lists the set. More generally, the refusal is "the interval set is empty", so it is computed, not hard-coded.

**Rationale**: The 4th character is the leading base58 digit of N below `KT1`. Its range follows from the version bytes. The ends of the range (`8`, `X`) cover only part of a 58^32 slice, so their expected cost per match is higher; computing `expected_rate` from the actual intervals handles that (spec edge case).

Case-insensitive examples: `clst` is accepted (`C` is reachable; `c` is not, and is dropped); `zz` is refused in both modes; `x` is accepted (`X`).

## R6 — Host verification path

**Decision**: Two host implementations:
- `Kt1_hash.address ~seed ~index`, from the repository's `Blake2b` (generalised `init` taking a digest size) and the base58 code, used to confirm every device hit before printing.
- An independent path with `Digestif.Make_BLAKE2B` (digest sizes 32 and 20) and `Digestif.SHA256`, used by `--verify`, by tests, and to cross-check the first path.

**Rationale**: FR-006 requires a host check independent from the kernel; 001 uses the same split (`Dump.digest` vs `Dump.digest_full`). digestif is already a dependency.

## R7 — Executable and CLI

**Decision**: A second executable, `octez-vanity-kt1`, in the same opam package and built on the same library. Its options mirror `octez-vanity-gpu` (devices, ranges, instances, stop conditions, progress, bench, list-devices), with `--text`, `--index` and `--verify SEED` specific to it. Full contract in `contracts/cli.md`.

**Rationale**: `octez-vanity-gpu` takes positional `DUMP NAME [SEED]`. Adding a `kt1` subcommand with cmdliner's `Cmd.group ~default` would make `kt1` ambiguous with a dump file of that name, and changes the protocol tool's help and parsing, which FR-012 asks to keep unchanged. `Multi_device.run` already takes the executable and its arguments, so the second executable gets several GPUs for free.

**Alternatives considered**: subcommand of `octez-vanity-gpu` (rejected above); an option `--kt1` on the existing executable (mixes two unrelated sets of positional arguments).

## R8 — Output format and escaping

**Decision**: One line per match on stdout:

```text
<36-char KT1 address> <16 digits> <OCaml string literal of the full seed>
```

The literal is `"` ^ `String.escaped seed` ^ `"`. `String.escaped` produces valid OCaml escapes (`\"`, `\\`, `\n`, `\ddd` for other bytes), so the literal denotes exactly the hashed bytes. The first two fields keep the `<hash> <digits>` shape of 001, so the multi-device supervisor and scripts can treat both tools alike.

**Rationale**: The spec requires a form that can be pasted into OCaml source (US1, edge case on escaping). Printing the full literal avoids the user concatenating text and digits by hand.

## R9 — Search driver reuse

**Decision**: Extract from `Search.run` the parts that depend on the protocol (start-up description, host confirmation of a hit, formatting of a match line) into a record of functions passed by the caller. Both executables use the same loop, stop conditions, progress and `stopped …` line. `Bench` gets the same treatment.

**Rationale**: FR-010 asks for identical stop/progress/resume behaviour; sharing the loop guarantees it and keeps the protocol path's output byte-identical (its cram tests must pass unchanged).

## R10 — Confirming addresses against the protocol

**Decision**: SC-002 is checked two ways:
- **Liquidity baking and bootstrap**: test vectors taken from the tezos tree (R1).
- **CLST**: from a protocol built from the tezos checkout, with the RPC `GET /chains/main/blocks/head/context/stez/contract_hash` (`lib_plugin/contract_services.ml`, module `CLST`; it requires the `native_contracts_enable` constant). In mockup mode: `octez-client --mode mockup --base-dir <tmp> create mockup --protocol-constants <file with native_contracts_enable: true>`, then `octez-client --mode mockup --base-dir <tmp> rpc get /chains/main/blocks/head/context/stez/contract_hash`. The same procedure, after changing the CLST seed in `init_storage.ml` to a found seed, demonstrates US1 scenario 2.

**Rationale**: The CLST address is not written anywhere in the tezos tree; the RPC is the protocol's own answer.

## R11 — Out of scope, confirmed

- Contracts originated by user operations (spec Assumptions): their operation hash covers a signed operation including a branch; each candidate would need a new signature. Not addressed.
- Searching several indices at once: no requirement asks for it. Requiring two contracts of one seed to both match multiplies the cost per match by roughly the cost of the second name, so it is impractical anyway.
