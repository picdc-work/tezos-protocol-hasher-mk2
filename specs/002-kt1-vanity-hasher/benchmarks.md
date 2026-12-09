# Benchmarks: KT1 vanity hasher

Machine: RTX 5070 Ti (CUDA/PTX, device 0), Ryzen 7 5700X3D. `--bench 8`, synthetic dumps from `mkdump <F> 2`.

## Sarek bump (T004, T005)

Protocol-hash rate, nonces/s, before and after moving Sarek from `d65ed53` to tag `20261205` (`30fc2448`).

| Dump layout | d65ed53 | 20261205 |
|---|---|---|
| A (F = 46) | 5.22e9, then 4.91e9, 5.04e9, 5.00e9 | 5.00e9, 5.07e9, 5.00e9, 5.03e9, 5.06e9, 5.04e9, 4.99e9 |
| B, host next-to-last (F = 15) | 5.01e9 | 5.07e9 |
| B, kernel (F = 9) | 4.99e9 | 5.02e9 |
| C (F = 3) | 2.57e9 | 2.52e9 |

No change beyond run-to-run noise (the first 5.22e9 was a single high sample; an A/B rebuild gave the same range for both versions).

With 20261205:
- every unit and cram test passes (`HASHER_REF_DIR=… TEZOS_DIR=… dune test --force`, 44 unit tests);
- `test/equivalence.exe` gives `CHECK OK` for F = 46, 15, 9 and 3 on Native, CUDA/PTX and CUDA/C;
- `test/literals` (new) writes `0x8000000000000000L`, `0x6a09e667f3bcc908L`, `0xbb67ae8584caa73bL`, `-1L`, `max_int`, `2^62` from a kernel and reads them back exactly on all three backends. New kernels may use 64-bit literals.

## Protocol check (T036)

2026-12-09, `~/dev/tezos/octez-client` built from tezos commit `a80ddb1f` (its `proto_alpha` has the same CLST seed and the `stez` RPCs as `1612fdcb3ea`):

```sh
octez-client --protocol ProtoALphaALphaALphaALphaALphaALphaALphaALphaDdp3zK --mode mockup --base-dir <tmp> create mockup
octez-client --mode mockup --base-dir <tmp> rpc get /chains/main/blocks/head/context/constants   # "native_contracts_enable": true
octez-client --mode mockup --base-dir <tmp> rpc get /chains/main/blocks/head/context/stez/contract_hash
# "KT1WCsbJx996ebZfutAitHYsZ8FUZFsTdaD7"
octez-vanity-kt1 --verify 'Once upon a time, the stars of the night sky guided fate, and this is a recollection of those times. ' | tail -1
# KT1WCsbJx996ebZfutAitHYsZ8FUZFsTdaD7
```

The protocol and the tool agree.

## Protocol hasher after the feature (T031)

Same dumps, `octez-vanity-gpu --bench 8 --device 0`, two runs each, at commit `1850c88`:

| Dump layout | nonces/s |
|---|---|
| A (F = 46) | 5.39e9, 5.38e9 |
| B, host next-to-last (F = 15) | 5.38e9, 5.38e9 |
| B, kernel (F = 9) | 5.31e9, 5.31e9 |
| C (F = 3) | 2.67e9, 2.67e9 |

No regression (the generated protocol kernels are byte-identical; the rates are at the top of the earlier range).

## KT1 search (T032, SC-003, SC-004)

`octez-vanity-kt1 --bench 6..8 --device 0 --text <TEXT>`, candidates/s:

| Text | Seed | Layout | candidates/s |
|---|---|---|---|
| CLST, 101 bytes | 117 bytes | A, one block | 2.66e9 (SC-003: ≥ 2e9) |
| 113 bytes | 129 | C | 1.73e9 |
| 117 bytes | 133 | B, kernel | 2.62e9 |
| 124 bytes | 140 | B, host next-to-last | 2.66e9 |
| 144 bytes | 160 | A, two blocks | 2.66e9 |
| CLST, Native backend (16 threads) | 117 | A | 8.5e6 |

Time to the first match with the CLST text, `--max-matches 1`, SEED 1 to 5 (wall clock, start-up included):

| Name | Expected candidates per match | Times (s) | Mean |
|---|---|---|---|
| `tezos` (5, insensitive) | 3.3e7 | 0.42, 0.40, 0.40, 0.39, 0.41 | 0.40 s (SC-004: < 5 s) |
| `tezosab` (7, insensitive) | 2.78e10 | 1.19, 5.18, 15.39, 11.99, 18.33 | 10.4 s (SC-004: < 2 min) |

Example matches: `KT1TeZoSSnyg56rufKddcKyVUN6TC4Lvb1js`, `KT1TezosABkqjTxD2DX2wMwcpozGf4GvLyVk`.

Each extra case-insensitive character multiplies the expected time by about 29 to 34: about 5 min for 8 characters and 3 h for 9 on this GPU.

## Whole-chunk equivalence (T033)

`test/equivalence.exe --kt1 --whole-chunks 2` (CLST text, index 0, target `ab`): `CHECK OK` for chunks 4242 and 4243, CUDA/PTX 147937 and 147488 hits, identical to Native. `test/equivalence.exe --kt1`: `CHECK OK` for the 6 seed lengths × 2 indices on Native, CUDA/PTX and CUDA/C.
