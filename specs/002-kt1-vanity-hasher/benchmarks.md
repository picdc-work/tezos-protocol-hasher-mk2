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
