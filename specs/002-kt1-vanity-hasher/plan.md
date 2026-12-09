# Implementation Plan: GPU Vanity Search for Protocol-Originated KT1 Addresses

**Branch**: `002-kt1-vanity-hasher` | **Date**: 2026-12-09 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification from `specs/002-kt1-vanity-hasher/spec.md`

## Summary

Find a seed text for `Operation_hash.hash_string` such that the contract the protocol originates from it (CLST, liquidity baking, bootstrap contracts…) gets a KT1 address spelling a chosen name from its 4th character. The address is `b58check(\002\090\121 ‖ Blake2b-160(Blake2b-256(seed) ‖ int32_be index))`, checked against known protocol addresses (research R1).

The approach reuses feature 001 almost entirely. The seed is `text ‖ 16 decimal digits`, so the 001 nonce space, layout cases, template and patch tables apply as is once `Dump` is generalised to any message with 16 digits at a known offset (R2). A second family of generated Sarek kernels appends the contract-hash compression to the 001 kernels (R3), with a 64-bit prefilter key on the 20-byte digest (R4). The search loop, device selection, multi-device supervisor and CLI conventions are shared through a small driver abstraction (R9), and a new executable `octez-vanity-kt1` exposes it (R7). The protocol-hash tool keeps its behaviour, output and performance.

## Technical Context

**Language/Version**: OCaml 5.x (the version of the project's local opam switch, as for 001)

**Primary Dependencies**: Sarek / SPOC (pinned in `octez-vanity-gpu.opam.template`; CUDA/PTX, CUDA/C, HIP and Native backends), digestif, zarith, cmdliner, unix. No new dependency.

**Storage**: N/A

**Testing**: dune tests: alcotest + qcheck unit tests (`test/unit`), cram CLI tests (`test/cli`), device/host equivalence executable (`test/equivalence.ml`), test vectors (`test/vectors`).

**Target Platform**: Linux x86_64 with an NVIDIA (CUDA) or AMD (HIP) GPU; CPU backend for tests and machines without a GPU.

**Project Type**: CLI tool plus library (`octez_vanity`), single dune project.

**Performance Goals**: ≥ 2·10^9 candidates/s on an RTX 5070 Ti for seeds of at most 128 bytes (SC-003); case-insensitive 5-character name in < 5 s and 7-character name in < 2 min on average (SC-004).

**Constraints**: `octez-vanity-gpu` output, options, exit codes and rates unchanged (FR-012); every printed match re-checked on the host by a path independent from the kernel (FR-006); output pasteable as an OCaml string literal (R8).

**Scale/Scope**: 10^16 seeds per text and index; names of 1 to 9 characters; about 800 new or changed lines of OCaml, similar in size to 001's host code.

## Constitution Check

*GATE: Must pass before Phase 0 research. Re-check after Phase 1 design.*

`.specify/memory/constitution.md` is still the unfilled template: it defines no principles or gates. There is nothing to violate. The plan follows the conventions feature 001 established instead: host reference before kernels, every hit re-checked on the host, generated straight-line kernels, cram tests for the CLI contract.

**Post-design re-check**: still no gates. No complexity to justify.

## Design overview

### Changes to existing modules

| Module | Change | Why |
|---|---|---|
| `src/blake2b.ml` | `init` takes an optional digest size (default 32). | Stage 2 is Blake2b-160 (R3, R6). |
| `src/dump.ml` → `src/layout.ml` + `src/dump.ml` | Extract a `Layout.t` built from bytes and a digits offset (suffix length derived), with the case thresholds `16 + suffix` and `2 + suffix`. `Dump.load` validates the file as today and builds a layout with suffix 4. | Long seeds use the 001 cases (R2). |
| `src/device_search.ml` | `prepare` takes a `Layout.t` and a kernel family (`Protocol` or `Kt1 of index`). The KT1 family passes the index word as an extra kernel argument. Template, patch tables, modes, launch and hit-buffer handling unchanged. | Shared device code. |
| `src/target.ml` | Parameterised by an address kind (version bytes, payload length, name position, key function, key space). Generic interval computation over the possible fixed leading strings. The protocol kind's intervals stay byte-identical. | KT1 target with 64-bit key (R4, R5). |
| `src/search.ml`, `src/bench.ml` | The loop takes a *problem* record (`describe`, `prepare`, `confirm`) instead of a dump and protocol hash. | Same stop/progress/resume behaviour for both tools (R9). |
| `gen/gen_kernel.ml` | Also emit `search_kt1_a/b/c`: the 001 kernels with only `s_0…s_3` kept and a constant-folded Blake2b-160 compression appended; KT1 key and filter. | R3. |
| `bin/main.ml` | Builds the protocol problem; no visible change. | FR-012. |

### New modules

| Module | Content |
|---|---|
| `src/kt1_hash.ml` | Address from seed and index; operation hash; base58check for the KT1 and operation-hash prefixes; digestif-based independent path (R1, R6). |
| `src/seed.ml` | Seed layout from a text; seed bytes for a nonce; OCaml literal (R8). |
| `bin/kt1_main.ml` | `octez-vanity-kt1` executable (contracts/cli.md). |

### Kernel (R3)

Per candidate, in case A: seed final block → `s_0…s_3`; then one compression with chaining value `IV ⊕ 0x01010014` and `v8…v15` read once per thread from a 16-word `h2` vector (large 64-bit literals are avoided, as in 001), message `[s_0; s_1; s_2; s_3; index_word; 0 × 11]`, `t0 = 36`, last block; key `bswap(f_0) xor 2^63`; binary search in the intervals; record `(thread, loop)` in the hit buffer. Cases B and C add the 001 next-to-last-block work before it.

## Implementation phases

Each phase ends with passing tests; the protocol tool's tests pass after every phase.

1. **Host reference** — `Blake2b.init ?digest_size`, `Kt1_hash`, `Seed`. Unit tests: vectors from research R1 (liquidity baking, bootstrap 0–2, CLST once confirmed by quickstart scenario 5); QCheck: repository Blake2b path = digestif path on random seeds and indices; literal round-trip (parsing the literal with the OCaml lexer gives the seed bytes).
2. **Layout refactor** — extract `Layout` from `Dump`. Regression: all 001 tests unchanged; unit tests of the case table of research R2 for suffix 0 and 4.
3. **Target generalisation** — address kinds, generic interval computation, reachable 4th characters, refusal message. Tests: protocol intervals byte-identical to the current ones for a set of names; QCheck soundness on random 20-byte digests (address matches ⇒ key in intervals); `8`/`X` and refusal cases.
4. **Kernels and device search** — generator for `search_kt1_*`, `Device_search` kernel families, KT1 equivalence in `test/equivalence.ml`: seed lengths 16, 117, 129, 133, 140 and 160 bytes (cases A single block, A, C, kernel B, host-penultimate B, A two blocks), indices 0 and a large one, on every available backend, hits compared with the host reference.
5. **Driver and CLI** — problem record in `Search`/`Bench`, `bin/kt1_main.ml`, multi-device through `Multi_device.run` with `--text` and `--index` forwarded. Cram tests: `--verify` vectors, short search on the CPU backend with fixed range, refused targets, index bounds, split/resume equality.
6. **Measure and document** — bench on the reference GPU (SC-003, SC-004), protocol tool rate unchanged (FR-012), README section for KT1 addresses, quickstart scenarios 5 and 6 run against a tezos checkout.

## Risks

| Risk | Mitigation |
|---|---|
| Register pressure of two unrolled compressions lowers occupancy below the SC-003 target. | 001's case C kernel already chains two compressions (2.41·10^9/s); stage 2 is lighter (constants, zero words). If needed, apply the launch-geometry findings of `specs/001-gpu-protocol-hasher/gpu-optimization.md`. |
| The CLST address computed here differs from the protocol's. | Quickstart scenario 5 checks it before it becomes a vector; the liquidity baking and bootstrap vectors already validate the formula. |
| Refactoring `Dump`, `Target` or `Search` changes the protocol tool. | Phase 2 and 3 regressions: 001 cram tests byte-identical, interval equality, rate check in phase 6. |
| Shell quoting of `--text` drops the trailing space of the CLST text. | The start-up summary prints the text length; the README example quotes the text; `--verify` confirms the full literal. |

## Project Structure

### Documentation (this feature)

```text
specs/002-kt1-vanity-hasher/
├── plan.md              # This file
├── research.md          # Phase 0: decisions R1–R11
├── data-model.md        # Phase 1: layouts, seed, index, address kind, target, match
├── quickstart.md        # Phase 1: validation scenarios
├── contracts/
│   └── cli.md           # Phase 1: octez-vanity-kt1 interface
├── checklists/
│   └── requirements.md  # spec quality checklist
└── tasks.md             # Phase 2 (/speckit-tasks, not created here)
```

### Source Code (repository root)

```text
bin/
├── dune                 # + executable octez-vanity-kt1
├── main.ml              # octez-vanity-gpu (protocol problem; behaviour unchanged)
└── kt1_main.ml          # NEW: octez-vanity-kt1
gen/
└── gen_kernel.ml        # + search_kt1_a/b/c
src/
├── blake2b.ml(i)        # init ?digest_size
├── layout.ml(i)         # NEW: message with 16 digits at an offset (from dump.ml)
├── dump.ml(i)           # file loading and validation, builds a Layout
├── seed.ml(i)           # NEW: seed layout, bytes, OCaml literal
├── kt1_hash.ml(i)       # NEW: address, operation hash, independent path
├── target.ml(i)         # address kinds, generic intervals
├── device_search.ml(i)  # kernel families, index argument
├── search.ml(i)         # problem record
├── bench.ml(i)          # problem record
└── …                    # nonce_space, multi_device, gpu_choice, protocol_hash, verify: unchanged
test/
├── unit/                # + test_kt1_hash.ml, test_seed.ml, test_layout.ml, KT1 cases in test_target.ml
├── cli/                 # + kt1_verify.t, kt1_search.t, kt1_ranges.t
├── equivalence.ml       # + KT1 mode over the seed lengths of phase 4
└── vectors/             # + kt1.txt (seed, index, operation hash, address)
```

**Structure Decision**: Single dune project, as in 001. The KT1 search is a second executable over the same `octez_vanity` library; shared code is generalised in place rather than copied.

## Complexity Tracking

No constitution violations to justify.
