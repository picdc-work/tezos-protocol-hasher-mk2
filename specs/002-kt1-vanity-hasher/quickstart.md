# Quickstart & Validation: `octez-vanity-kt1`

**Feature**: `specs/002-kt1-vanity-hasher` | **Date**: 2026-12-09

Scenarios that prove the feature works end to end. Interface: [contracts/cli.md](contracts/cli.md). Entities: [data-model.md](data-model.md).

## Prerequisites

- This repository built as for feature 001 (`dune build`), with a CUDA or HIP GPU for the GPU scenarios.
- For scenarios 5 and 6: a tezos/tezos checkout with `octez-client` built from it (`make octez-client`), and a branch or worktree you may modify.

## 1. Known addresses (US2, SC-002)

```sh
octez-vanity-kt1 --verify 'Drip, drip, drip.'
# o…                                     (operation hash)
# KT1TxqZ8QtKvLu3V3JH7Gx58n7Co8pgtpQU5   (liquidity baking)

for i in 0 1 2; do octez-vanity-kt1 --verify 'Un festival de GADT.' --index $i | tail -1; done
# KT1QuofAgnsWffHzLA7D78rxytJruGHDe7XG
# KT1CSKPf2jeLpMmrgKquN2bCjBTkAcAdRVDy
# KT1SLWhfqPtQq7f4zLomh8BNgDeprF9B6d2M
```

Expected: exactly these addresses. The first two bootstrap addresses and the liquidity baking address appear in the tezos tree (research R1).

## 2. Short search (US1, SC-001)

```sh
CLST='Once upon a time, the stars of the night sky guided fate, and this is a recollection of those times. '
octez-vanity-kt1 --text "$CLST" clst --max-matches 3
```

Expected: three lines `<KT1 address> <16 digits> "<seed>"` within a few seconds; each address reads `KT1` then `clst` in any case (`KT1Clst…`, `KT1CLST…`…). stderr shows layout case A (117-byte seed) and ends with `stopped reason=max-matches …`.

For each line, `octez-vanity-kt1 --verify "$CLST<digits>"` must print the same address.

## 3. Refused targets (FR-005)

```sh
octez-vanity-kt1 --case-sensitive zz ; echo "exit=$?"
octez-vanity-kt1 0abc ; echo "exit=$?"
```

Expected: an `error:` line naming the possible 4th characters (first command) or the invalid base58 character (second command), nothing on stdout, `exit=2`.

## 4. Split and resume (US3, SC-005)

```sh
octez-vanity-kt1 --text "$CLST" ab --start 0 --count 4 > all.txt
octez-vanity-kt1 --text "$CLST" ab --start 0 --count 4 --timeout 2 > part1.txt   # note next_chunk=C
octez-vanity-kt1 --text "$CLST" ab --start C --count $((4 - C)) > part2.txt
sort all.txt | diff - <(sort part1.txt part2.txt)
```

Expected: no difference. Same check with `--instance 0/2` and `1/2`.

## 5. CLST address from the protocol (SC-002, research R10)

From the tezos checkout (the alpha mockup enables `native_contracts_enable` by default; check with the `constants` RPC):

```sh
octez-client --protocol ProtoALphaALphaALphaALphaALphaALphaALphaALphaDdp3zK \
  --mode mockup --base-dir /tmp/kt1-mockup create mockup
octez-client --mode mockup --base-dir /tmp/kt1-mockup \
  rpc get /chains/main/blocks/head/context/stez/contract_hash
octez-vanity-kt1 --verify "$CLST" | tail -1
```

Expected: the two addresses are identical. Once confirmed, the address becomes a test vector of the repository.

## 6. Vanity CLST end to end (US1 scenario 2, SC-006)

1. Pick a line from scenario 2, e.g. `<addr> <digits> "<seed>"`.
2. In `src/proto_alpha/lib_protocol/init_storage.ml`, replace the string in `initialize_accumulator_native_contract` by the printed literal.
3. Rebuild `octez-client` and repeat scenario 5.

Expected: the RPC returns `<addr>`.

## 7. Speed (SC-003, SC-004)

```sh
octez-vanity-kt1 --bench 10 --text "$CLST"
octez-vanity-kt1 --text "$CLST" clstab --max-matches 1   # time it
```

Expected on the RTX 5070 Ti: at least 2·10^9 candidates/s; a case-insensitive 5-character name in under 5 s including start-up.

## 8. Protocol tool unchanged (FR-012)

```sh
dune test
octez-vanity-gpu --bench 10 proto_to_hash.txt
```

Expected: every 001 test passes unchanged, and the protocol-hash rate matches the 001 record (README, Performance) within measurement noise.
