---

description: "Task list for the GPU vanity search for protocol-originated KT1 addresses"
---

# Tasks: GPU Vanity Search for Protocol-Originated KT1 Addresses

**Input**: Design documents from `specs/002-kt1-vanity-hasher/`

**Prerequisites**: plan.md, spec.md, research.md, data-model.md, contracts/cli.md, quickstart.md

**Tests**: Included. Correctness is a success criterion. SC-001 requires every printed address to be the protocol's, SC-002 requires the known addresses, SC-005 requires exact split/resume, and FR-012 requires the protocol tool to stay unchanged. The plan defines unit, equivalence and cram tests. In each phase, write the tests first and check that they fail before implementing.

**Organization**: Tasks are grouped by user story: US1 is the KT1 search, US2 is verification of a seed, US3 is search control (devices, ranges, resumption, index, bench).

## Format: `[ID] [P?] [Story] Description`

- **[P]**: can run in parallel (different files, no dependency on an incomplete task)
- **[Story]**: user story the task belongs to (US1, US2, US3)

## Conventions for every task

- **Paths** are relative to the repository root. Build and test with `eval $(opam env --switch=. --set-switch) && dune build && dune test`.
- **Regression rule (FR-012)**: after every task that touches an existing module, `dune test` must pass with the 001 tests unchanged. Do not edit any existing `test/cli/*.t` expected output.
- **Address function** (research R1): `op = Blake2b-256(seed)`; `D = Blake2b-160(op ‖ int32_be index)`; `address = base58(0x02 0x5a 0x79 ‖ D ‖ SHA256(SHA256(0x025a79 ‖ D))[0..3])`. The operation-hash prefix for base58 is `\005\116` (addresses start with `o`, 51 characters).
- **Ground truth** (research R1; computed independently with Python `hashlib` and found in the tezos tree):
  - `"Drip, drip, drip."`, index 0 → `KT1TxqZ8QtKvLu3V3JH7Gx58n7Co8pgtpQU5`
  - `"Un festival de GADT."`, index 0 → `KT1QuofAgnsWffHzLA7D78rxytJruGHDe7XG`
  - `"Un festival de GADT."`, index 1 → `KT1CSKPf2jeLpMmrgKquN2bCjBTkAcAdRVDy`
  - `"Un festival de GADT."`, index 2 → `KT1SLWhfqPtQq7f4zLomh8BNgDeprF9B6d2M`
  - CLST seed (101 bytes, ends with one space): `"Once upon a time, the stars of the night sky guided fate, and this is a recollection of those times. "`, index 0 → `KT1WCsbJx996ebZfutAitHYsZ8FUZFsTdaD7`, confirmed by T036 with the protocol's RPC.
- **Sarek gotchas** (from `specs/001-gpu-protocol-hasher/tasks.md`) still apply:
  - pass large 64-bit constants through `int64 vector`s, never as literals, **with the Sarek commit pinned before T004** (`d65ed53`, where `quote_int64` goes through `Int64.to_int`). Once T004 and T005 are done, literals outside `[-2^62, 2^62)` may be used in new kernels;
  - shift counts on `int64` are `int64`;
  - bind operands to a `let` before `lsr`;
  - generate fully unrolled code;
  - use `atomic_add_global_int32` on a global vector.
- **Layout cases for seeds** (research R2): with `L = |T| + 16` and `F = ((L−1) mod 128) + 1`, the case is A if `F ≥ 16`, `Host_penultimate` if `8 ≤ F < 16`, `Kernel_b` if `2 ≤ F < 8`, and C if `F = 1`. Seed lengths used in tests: 16, 117, 129, 133, 140, 160 → A (one block), A, C, `Kernel_b`, `Host_penultimate`, A (two blocks).

---

## Phase 1: Setup (Shared Infrastructure)

**Purpose**: build stanzas and test data for the new executable, and the Sarek bump that removes the 64-bit literal workaround.

- [X] T001 Add the `octez-vanity-kt1` executable stanza to `bin/dune`: `(executable (name kt1_main) (public_name octez-vanity-kt1) (package octez-vanity-gpu) (modules kt1_main) (libraries octez_vanity cmdliner unix))`. Add `(modules main)` to the existing `main` stanza so that the two executables do not share modules. Create a placeholder `bin/kt1_main.ml` that prints usage to stderr and exits 2, so the build passes.
- [X] T002 [P] Create `test/vectors/kt1.txt`, one `<index> <address> <seed as OCaml literal>` per line, with the five ground-truth entries of the conventions. Precede the CLST line with a comment line `# unconfirmed: check with quickstart scenario 5 (T036)`. Add the file to the `deps` of `test/unit/dune`.
- [X] T003 [P] Add `%{bin:octez-vanity-kt1}` to the `deps` of the cram stanza in `test/cli/dune`.

- [X] T004 Bump Sarek to release tag `20261205` (commit `30fc2448edf9e9c74f1a1827b3819352bccc0c26`, 157 commits after the pinned `d65ed53`). It already fixes 64-bit literals: upstream commit `75a290a4`, "fix(ppx,codegen): int64 kernel literals keep bit 63", makes `quote_int64` in `sarek/ppx/Sarek_quote_ir.ml` use `eint64` instead of going through `Int64.to_int`. Steps:
  - replace the commit in the four `pin-depends` entries (`spoc.dev`, `sarek.dev`, `sarek-cuda.dev`, `sarek-hip.dev`) of `octez-vanity-gpu.opam.template`;
  - regenerate `octez-vanity-gpu.opam` with `dune build`;
  - update the local switch with `opam install . --deps-only --with-test -y`, or re-pin from `~/dev/Sarek` checked out at the tag;
  - fix any API change the build reports in `src/` (in particular `src/device_search.ml`, which uses `Sarek_native.Native_plugin`, `Sarek_cuda`, `Sarek_hip`, `Spoc_framework.Shared_memory_query` and `Execute.run_vectors`);
  - do not move to a later `main` commit without a reason: the tag is a release snapshot.
- [X] T005 Check that the Sarek bump changes nothing for the protocol tool (FR-012):
  - `HASHER_REF_DIR=$HOME/dev/tezos-protocol-hasher TEZOS_DIR=$HOME/dev/tezos dune test` passes unchanged;
  - `test/equivalence.exe` passes on every backend present;
  - `octez-vanity-gpu --bench 10` on `mkdump` dumps of layout cases A, B and C gives the README rates within noise (5.18·10^9, about 4.8·10^9, 2.41·10^9 on the RTX 5070 Ti).

  Record the before/after rates in `specs/002-kt1-vanity-hasher/benchmarks.md`. If a rate drops, find the Sarek commit responsible (`git bisect` between `d65ed53` and the tag, rebuilding through a local pin) before going further, and report it to the user.

  Then write a quick kernel test in `test/equivalence.ml`, or a small Sarek kernel in `test/unit/`, that writes `0x8000000000000000L` and `0x6a09e667f3bcc908L` (as literals) to an `int64 vector` on every backend. If it passes, new kernels may use 64-bit literals. If it fails, keep the vector workaround and report it to the user.

---

## Phase 2: Foundational (Blocking Prerequisites)

**Purpose**: host reference and generalised layout, used by every story.

**⚠️ CRITICAL**: no user story work can begin until this phase is complete.

### Tests (write first, must fail)

- [X] T006 [P] Create `test/unit/test_kt1_hash.ml` and register it in `test/unit/test_unit.ml`:
  - every line of `test/vectors/kt1.txt` gives its address with `Kt1_hash.address` and with `Kt1_hash.address_reference`;
  - QCheck (300 cases), random seeds of 0 to 300 bytes and random indices in `[0, 2^31)`: the two paths agree;
  - `Kt1_hash.operation_hash "Drip, drip, drip."` is a 51-character string that starts with `o`;
  - every computed address is 36 characters long and starts with `KT1`.
- [X] T007 [P] Create `test/unit/test_layout.ml` and register it:
  - for suffix 0 and the six seed lengths of the conventions, `Layout.make` gives the expected `layout_case` and mode;
  - for suffix 4, the case thresholds are F ≥ 20 and F ≥ 6, as in `Dump`;
  - `Layout.digest` equals digestif's Blake2b-256 of the bytes with the nonce written in, for random nonces and lengths 16…400.
- [X] T008 [P] Create `test/unit/test_seed.ml` and register it:
  - `Seed.bytes (Seed.make text) n = text ^ Printf.sprintf "%016Ld" n`;
  - `Seed.literal` round-trip: for random byte strings (including `"`, `\`, newlines and bytes ≥ 128), lexing the literal with `Scanf.sscanf lit "%S" Fun.id` gives back the bytes;
  - the CLST text gives a 117-byte seed in layout case A.

### Implementation

- [X] T009 In `src/blake2b.ml`/`.mli`, change `init` to `init : ?digest_size:int -> unit -> int64 array` (default 32), setting `h0 = iv0 xor (0x01010000 lor digest_size)`. Change `digest_of_state` to take `?digest_size` (default 32) and return that many bytes. Existing callers are unchanged.
- [X] T010 Create `src/layout.ml`/`.mli` from the layout part of `src/dump.ml`. It defines a private record `t` with the fields of the data-model's "Message layout" table (`data`, `length`, `digits_offset`, `suffix`, `final_block_length`, `final_block_offset`, `layout_case`, `base_offset`, `base_state`), plus:
  - `make : Bytes.t -> digits_offset:int -> t`, which requires `0 ≤ digits_offset ≤ L − 16` and sets the case to "A if `F ≥ 16 + suffix`; B if `F ≥ 2 + suffix`; else C";
  - `with_nonce`, `blocks_with_nonce`, `digest` and `digest_full` (moved from `Dump`);
  - `case_name`.

  Move `layout_case` to `Layout` and re-export it from `Dump` (`type layout_case = Layout.layout_case = A | B | C`).
- [X] T011 Rewrite `src/dump.ml`/`.mli` on top of `Layout`:
  - `Dump.t` keeps every field name used today (`path`, `data`, `length`, `digits_offset`, `final_block_length`, `final_block_offset`, `layout_case`, `base_offset`, `base_state`), and adds `layout : Layout.t`;
  - `load` validates exactly as today (same error messages) and builds the layout with `digits_offset = L − 20`;
  - `digest`, `digest_full`, `with_nonce` and `blocks_with_nonce` delegate to `Layout`.

  Run `dune test`: every 001 test must pass unchanged.
- [X] T012 [P] Create `src/kt1_hash.ml`/`.mli`:
  - `contract_prefix = "\002\090\121"` and `operation_prefix = "\005\116"`;
  - `b58check : prefix:string -> string -> string`, written generically, with the double SHA-256 checksum and leading-zero handling (`'1'` per leading zero byte of payload); reuse `Protocol_hash.b58_encode_z`/`z_of_be`, exposing them in `src/protocol_hash.mli` if needed;
  - `index_bytes : int -> string`: 4 bytes, big-endian;
  - `contract_digest : seed:string -> index:int -> string` (20 bytes), with the repository's `Blake2b` (`init ~digest_size:32`, then `init ~digest_size:20` on the 36 bytes);
  - `address : seed:string -> index:int -> string`;
  - `operation_hash : string -> string`;
  - `address_reference`, which computes the same thing with `Digestif.Make_BLAKE2B` (digest sizes 32 and 20) and `Digestif.SHA256`, independently of `Blake2b`;
  - `valid_index : int -> bool`: `0 ≤ i ≤ 2147483647`.
- [X] T013 [P] Create `src/seed.ml`/`.mli`:
  - `type t = {text : string; layout : Layout.t}`;
  - `make : string -> t`, building the layout from `text ^ "0000000000000000"` with `digits_offset = String.length text` (suffix 0);
  - `bytes : t -> int64 -> string`;
  - `literal : string -> string` (`"\"" ^ String.escaped s ^ "\""`);
  - `blocks : t -> int`, the number of Blake2b blocks of the seed.

**Checkpoint**: T006–T008 pass; `dune test` passes the 001 tests unchanged.

---

## Phase 3: User Story 1 — Find a seed text for a chosen KT1 name (Priority: P1) 🎯 MVP

**Goal**: `octez-vanity-kt1 [--text T] NAME` prints `<address> <digits> <literal>` lines found on the GPU and checked on the host.

**Independent Test**: quickstart scenario 2. Every printed line is re-checked with `Kt1_hash.address_reference` (cram) and with `--verify` once US2 is done.

### Tests (write first, must fail)

- [X] T014 [P] [US1] In `test/unit/test_target.ml`, add KT1 cases:
  - protocol regression: for the names `a`, `pa`, `tezos`, `PARIS` (sensitive) and `zzzzzzzzz` (sensitive), `Target.make ~kind:Protocol` gives exactly the interval arrays the current code gives (record them once, before the change, as literals in the test);
  - KT1 soundness, QCheck with 2000 random 20-byte digests and random names of 1 to 4 characters: if `Target.matches t (address of D)` then `Target.in_intervals t (Target.key Contract D)`;
  - KT1 refusals: `zz` sensitive, `z` sensitive and `zz` insensitive are refused with exactly the message of contracts/cli.md ("the 4th character of a KT1 address is one of 8-9, A-H, J-N, P-X; 'z' cannot appear there"); `clst`, `x`, `8` (insensitive) are accepted;
  - `Target.reachable Contract` is the string `"89ABCDEFGHJKLMNPQRSTUVWX"`;
  - the name is matched at position 3: `Target.matches` on `"KT1Clst…"` with name `clst` is true, and on `"KT1xClst…"` it is false.
- [X] T015 [P] [US1] In `test/equivalence.ml`, add a `--kt1` mode. For each of the six seed lengths of the conventions (text of random printable bytes, fixed seed), indices 0 and 2147483647, target `ab` (insensitive), and every available backend:
  - run `Device_search.run_chunk ~nthreads:20000` on chunk 7;
  - compare its hits with a host reference that computes, for every nonce of those threads, `Target.key Contract (Kt1_hash.contract_digest …)` and tests `Target.in_intervals`;
  - fail on any difference, and on any hit whose `address_reference` does not satisfy `Target.matches` when the reference says it should.

  Add the mode to the `test/dune` rule that runs equivalence, if there is one; otherwise document the command in the file header.
- [X] T016 [P] [US1] Create `test/cli/kt1_search.t`, on the CPU backend (`--cpu`), with `--text 'test seed '`:
  - `octez-vanity-kt1 --cpu --text 'test seed ' a --start 0 --count 1 --max-matches 3` prints 3 lines; for each line, a small check (add a `mkdump --kt1-address SEED INDEX` mode to `test/support/mkdump.ml`, using digestif independently) confirms that the address is the one of the literal's seed, that it starts with `KT1A` or `KT1a`, and that the digits field equals the literal's last 16 characters;
  - stderr's last line matches `stopped reason=max-matches …`;
  - refused targets `zz` (`--case-sensitive`) and `0abc` exit 2 with the messages of contracts/cli.md and print nothing on stdout.

### Implementation

- [X] T017 [US1] Generalise `src/target.ml`/`.mli` with an address kind (research R4, R5; data-model "Address kind"):
  - `type kind = Protocol | Contract`, and `make : ?case_mode:case_mode -> ?kind:kind -> string -> (t, string) result` with default `Protocol`;
  - per kind: version bytes, payload length (32 / 20), encoded length (51 / 36), name position (2 / 3), key function (`Protocol`: the current `top64`; `Contract`: `be64(D[0..7]) xor 0x8000000000000000`), and key space (2^48 / 2^64);
  - `key : kind -> string -> int64` takes a digest;
  - interval computation: for every base58 prefix of length `name_position` between the prefixes of `N_min` and `N_max`, and every name variant, the interval of `N`, clipped to `[N_min, N_max]` and mapped to keys. Protocol: `N >> (total_bits − 64)`, as today. Contract: `((N − N_min) >> 128) − 2^63` as a signed int64, i.e. the unsigned key xor 2^63. Merge adjacent intervals;
  - `reachable : kind -> string`, the characters possible at `name_position`;
  - refusal when the interval set is empty, with the contracts/cli.md message;
  - `matches` uses the kind's name position;
  - `expected_rate = key_space / covered`.

  Keep `top64` exported for 001 callers. T014 must pass, including the protocol regression.
- [X] T018 [US1] Extend `gen/gen_kernel.ml` to emit `search_kt1_a`, `search_kt1_b` and `search_kt1_c` after the existing three kernels, which must stay byte-identical (diff the generated `_build/default/src/kernels.ml` before and after for the first three kernels). Each KT1 kernel:
  - has the 001 parameters plus `(h2 : int64 vector)` (16 words: stage-2 chaining value 0–7, stage-2 `v8…v15` 8–15) and `(idx : int64)` (the index word), inserted before `hit_count`;
  - computes the seed's final compression with `~outs:[0;1;2;3]`;
  - runs `compress` with `hin` = `h2.(0..7)` read once before the loop, `vin` = `h2.(8..15)`, and `m` = `[|"f_0";"f_1";"f_2";"f_3";"idx";"0L" × 11|]` (the stage-1 outputs; use a distinct tag such as `"c"` for stage 2), with `~outs:[0]`;
  - filters on `key = bswap64(c_0) xor 0x8000000000000000` (byte swap written with shifts and masks). The sign-bit constant and the stage-2 chaining value may be literals once T005 is done; otherwise they go through `h2`. Pick one form and keep the `h2` argument either way, so that the host code does not depend on the Sarek version;
  - uses the same interval search and hit recording as `filter_and_record`. Factor that function by taking the key expression as a parameter, without changing the code it emits for the 001 kernels.
- [X] T019 [US1] Extend `src/device_search.ml`/`.mli`:
  - `type family = Protocol | Kt1 of int` (the index);
  - `prepare : ?family:family -> device -> Layout.t -> Target.t -> ctx`, with default `Protocol`;
  - keep a compatibility wrapper `prepare_dump : device -> Dump.t -> Target.t -> ctx`, or update the callers;
  - the KT1 family selects `Kernels.search_kt1_*` for the same modes, builds `h2` (`Blake2b.init ~digest_size:20 ()`, then `iv` with `v12 xor 36` and `v14` negated), and passes `Int64 idx` where `idx` is the index's 4 big-endian bytes placed in the low 32 bits of a little-endian word: `b0 lor (b1 lsl 8) lor (b2 lsl 16) lor (b3 lsl 24)`, with `b0` the index's most significant byte;
  - read the `vinit` length and `t0` from the layout (`final_block_offset`, `length`) as today.

  T015 must pass on Native and on every GPU present.
- [X] T020 [US1] Refactor `src/search.ml`/`.mli` around a problem record (research R9; data-model "Search problem"): `type problem = {describe : out_channel -> prefix:string -> unit; ctx : Device_search.ctx; target : Target.t; confirm : int64 -> string option}`. `run` takes `~problem` instead of `~dump ~target`. The loop, stop conditions, rate report, progress and `stopped` line stay as they are. Add `protocol_problem : dump:Dump.t -> target:Target.t -> device:Device_search.device -> problem`, which reproduces today's start-up lines and `<hash> <digits>` output exactly. Update `bin/main.ml` to use it. The 001 cram tests must pass unchanged.
- [X] T021 [US1] Add `Search.kt1_problem : seed:Seed.t -> index:int -> target:Target.t -> device:Device_search.device -> problem`:
  - `describe` prints the device, then `seed: text <n> bytes, seed <L> bytes, <k> block(s), layout case <X>`, then `index: <i>`, then the target line as in 001;
  - when `Seed.blocks > 1`, it prints `warning: the seed spans <k> Blake2b blocks; each candidate costs <c> compressions instead of 2`;
  - `confirm n` computes `Kt1_hash.address ~seed:(Seed.bytes seed n) ~index`, checks `Target.matches`, and returns `Some (address ^ " " ^ digits ^ " " ^ Seed.literal seed_bytes)`.
- [X] T022 [US1] Implement the search mode of `bin/kt1_main.ml` with cmdliner, as in contracts/cli.md:
  - positional `NAME [SEED]`;
  - options `--text`, `--index`, `--case-sensitive`, `--start`, `--count`, `--instance`, `--device`, `--cpu`, `--list-devices`, `--max-matches`, `--timeout` and `--progress`;
  - validate `--index` with `Kt1_hash.valid_index` (message "--index <n>: expected an integer in [0, 2147483647]", exit 2);
  - build `Target.make ~kind:Contract`;
  - for a single device, call `Search.run ~problem:(Search.kt1_problem …)` after `install_signal_handlers`.

  Factor the range and device helpers of `bin/main.ml` (`range_of`, `select_devices`, `fail`) into a small shared module, e.g. `src/cli_common.ml`, rather than copying them. The exit codes are those of 001.

**Checkpoint**: T014–T016 pass; quickstart scenario 2 works on a GPU; the 001 tests are unchanged.

---

## Phase 4: User Story 2 — Check a seed and see its address (Priority: P2)

**Goal**: `octez-vanity-kt1 --verify SEED [--index N]` prints the operation hash and the address.

**Independent Test**: quickstart scenarios 1 and 5.

### Tests (write first, must fail)

- [X] T023 [P] [US2] Create `test/cli/kt1_verify.t`:
  - `--verify 'Drip, drip, drip.'` prints two lines, the second being `KT1TxqZ8QtKvLu3V3JH7Gx58n7Co8pgtpQU5`;
  - `--verify 'Un festival de GADT.' --index 0`, `1` and `2` print the three bootstrap addresses of the conventions;
  - the CLST seed, passed with its trailing space, gives `KT1WCsbJx996ebZfutAitHYsZ8FUZFsTdaD7` (comment: unconfirmed until T036);
  - `--index -1` and `--index 2147483648` exit 2 with the contracts/cli.md message;
  - `--verify ''` (empty seed) prints an address and exits 0.

### Implementation

- [X] T024 [US2] Add the `--verify SEED` mode to `bin/kt1_main.ml`. It prints `Kt1_hash.operation_hash seed`, then the address, both computed with the digestif path (`address_reference`; add `operation_hash_reference` if needed). `--text` is ignored. No device is initialised.
- [X] T025 [US2] In `test/cli/kt1_search.t` (T016), for each printed match, run `octez-vanity-kt1 --verify` on the seed taken from the literal (`eval` of the literal through `printf '%s'` is fragile, so use the `mkdump --kt1-address` helper's literal decoding) and compare the addresses.

**Checkpoint**: T023 passes; quickstart scenario 1 gives the expected addresses.

---

## Phase 5: User Story 3 — Control the search like the protocol hasher (Priority: P3)

**Goal**: several devices, ranges, instances, resumption, any index, benchmark.

**Independent Test**: quickstart scenario 4. A split or resumed search prints the same set of lines as one uninterrupted run.

### Tests (write first, must fail)

- [X] T026 [P] [US3] Create `test/cli/kt1_ranges.t`, on `--cpu` with `--text 'range test '` and target `a`:
  - `--start 3 --count 2` equals the union of `--start 3 --count 1` and `--start 4 --count 1` (sorted);
  - `--instance 0/2` and `--instance 1/2` over `--start 0 --count 4` give the union of the full run;
  - a run with `--count 3 --timeout 0.000001` reports a `next_chunk`, and resuming from it covers the rest with no duplicates;
  - each `stopped` line has the 001 format.
- [X] T027 [P] [US3] In `test/cli/kt1_search.t`, add `--index 5` and `--index 2147483647` runs. Every printed address equals `mkdump --kt1-address <seed> <index>` for that index, and differs from the index-0 address of the same seed.
- [X] T028 [P] [US3] Create `test/cli/kt1_devices.t`, modelled on `test/cli/supervisor.t` and `devices.t`, using the existing `supervisor-probe` helper. When several devices are given, the worker command lines include `--text`, `--index`, `--case-sensitive`, `--timeout`, `--max-matches` and `--progress` as given, plus the per-device `--device/--start/--count`.

### Implementation

- [X] T029 [US3] In `bin/kt1_main.ml`, for several selected devices, call `Multi_device.run ~exe:Sys.executable_name` with `common_args` that include `NAME`, `--text TEXT`, `--index N` and every option forwarded by `bin/main.ml`. Check that `--text` containing spaces, quotes or a leading `-` is passed as one argument: use the `--text=VALUE` form.
- [X] T030 [US3] Generalise `src/bench.ml`/`.mli` to take a function `device -> Device_search.ctx` (or a problem builder) instead of a dump. Keep `octez-vanity-gpu --bench` output identical (its cram test, if any, passes unchanged). Add `--bench SECONDS` to `bin/kt1_main.ml`, defaulting `--text` to 101 `x` bytes when not given (contracts/cli.md), and printing `<framework> <device name> <candidates/s>` per device.

**Checkpoint**: T026–T028 pass; quickstart scenario 4 holds on a GPU and with `--device all-gpus` when several GPUs are present.

---

## Phase 6: Polish & Cross-Cutting Concerns

- [X] T031 Run `octez-vanity-gpu --bench 10 proto_to_hash.txt` (or a `mkdump` dump of each layout case) before and after the feature on the reference GPU, and record both in `specs/002-kt1-vanity-hasher/benchmarks.md`. The protocol rate must match the 001 record in `README.md` within noise (FR-012).
- [X] T032 Run `octez-vanity-kt1 --bench 10` with the CLST text, and with texts of 113, 117, 124 and 144 bytes (cases C, `Kernel_b`, `Host_penultimate`, A with two blocks), and time `--max-matches 1` searches for 5- and 7-character case-insensitive names (five runs each). Record the results in `specs/002-kt1-vanity-hasher/benchmarks.md`. Check SC-003 (≥ 2·10^9/s, case A) and SC-004 (5 characters < 5 s; 7 characters < 2 min on average). If SC-003 fails, try the launch-geometry options of `specs/001-gpu-protocol-hasher/gpu-optimization.md` before changing the kernel.
- [X] T033 [P] Run `test/equivalence.exe --kt1` with whole-chunk checks (`--whole-chunks 2`) on every GPU available, and record the command and result in `specs/002-kt1-vanity-hasher/benchmarks.md`.
- [X] T034 [P] Add a "KT1 addresses for protocol-originated contracts" section to `README.md`. It explains:
  - the address formula and what CLST, liquidity baking and bootstrap contracts use;
  - a step-by-step guide: search with `--text "$CLST"` (quote the trailing space), check with `--verify`, paste the literal into `init_storage.ml`, confirm with the mockup RPC;
  - the 4th-character range and why;
  - expected times;
  - the options table, with a link to `specs/002-kt1-vanity-hasher/contracts/cli.md`.
- [X] T035 [P] Update the `doc` and `description` fields of `octez-vanity-gpu.opam.template` and `dune-project`, if they describe the package as protocol-only, to mention the KT1 executable. Regenerate the `.opam` file with `dune build`.
- [X] T036 Confirm the CLST address against the protocol (quickstart scenario 5). In a tezos checkout, create a mockup with `native_contracts_enable: true` and query `/chains/main/blocks/head/context/stez/contract_hash`. If it equals `KT1WCsbJx996ebZfutAitHYsZ8FUZFsTdaD7`, remove the "unconfirmed" comments in `test/vectors/kt1.txt`, `test/cli/kt1_verify.t` and these conventions. If it differs, stop and investigate research R1 before anything else.
- [ ] T037 Run quickstart scenario 6 end to end: take a found seed for a short name, put it in `init_storage.ml` in a tezos worktree, rebuild, query the RPC, and check that the address is the printed one. Record the commands and the result in `specs/002-kt1-vanity-hasher/benchmarks.md` (section "Protocol check"). Do not commit to the tezos checkout.
  - **Not done (2026-12-09)**: it needs an `octez-client` rebuilt from a tezos worktree with the changed seed (about 20 GB of build and a long compilation), and the main tezos checkout has local changes. T036 already checks, with the protocol's RPC, the formula on the current seed; changing the seed only changes the input of `Operation_hash.hash_string`. Waiting for the user's decision.
- [X] T038 Run every quickstart scenario (1–8) and fix any deviation. Run `dune build @fmt` if ocamlformat is configured. Check that `git diff` shows no change to existing `test/cli/*.t` files.
  - Done 2026-12-09: scenarios 1–5, 7 and 8 pass, through the cram tests, `equivalence.exe --kt1`, the mockup RPC and the benchmarks in `benchmarks.md`; scenario 6 is T037. `dune build @fmt` cannot run: ocamlformat is not installed in the switch. Every cram test passes with `--force --cache=disabled`; no existing `.t` file changed.

---

## Dependencies & Execution Order

### Phase dependencies

- **Setup (T001–T005)**: none for T001–T004. T005 needs T004. Do them before US1, so that the KT1 kernels are written and measured against the final Sarek; if they are postponed, the kernels use the vector workaround.
- **Foundational (T006–T013)**: after Setup. T009 comes before T010, which comes before T011. T012 needs T009. T013 needs T010.
- **US1 (T014–T022)**: after Foundational. T017 comes before T019 (key and intervals). T018 comes before T019. T019 comes before T020 and T021. T022 is last.
- **US2 (T023–T025)**: after Foundational only (T012), so it can be done in parallel with US1. T025 also needs T016 (US1).
- **US3 (T026–T030)**: after US1 (T022).
- **Polish (T031–T038)**: after the stories they measure or document. T036 can run as soon as US2 is done, and should run early to settle the CLST vector.

### Within each story

Tests come first and must fail. Then: target or kernel, device search, driver, CLI.

### Parallel opportunities

- Setup: T002, T003 and T004.
- Foundational tests: T006, T007 and T008; then T012 and T013 (different files), once T009 and T010 are done.
- US1 tests: T014, T015 and T016. T017 (target) and T018 (generator) touch different files and can run in parallel.
- US2 can run alongside US1 after Phase 2.
- US3 tests: T026, T027 and T028.
- Polish: T033, T034 and T035.

## Parallel Example: User Story 1

```text
# Tests together (different files):
T014 test/unit/test_target.ml   — KT1 intervals, refusals, protocol regression
T015 test/equivalence.ml        — --kt1 device vs host
T016 test/cli/kt1_search.t      — CLI search on --cpu

# Then, in parallel:
T017 src/target.ml              — address kinds
T018 gen/gen_kernel.ml          — search_kt1_a/b/c
```

## Implementation Strategy

### MVP (User Story 1 only)

1. Phase 1 and Phase 2: host reference, layouts. The 001 tests still pass.
2. Phase 3: KT1 target, kernels, driver, CLI.
3. **Stop and validate**: quickstart scenario 2 on the GPU, equivalence on every backend.
4. The MVP already finds a vanity seed for CLST. Checking it needs US2 or a manual protocol build.

### Incremental delivery

1. US1: search (MVP).
2. US2: `--verify`, then T036 to confirm CLST. It can be done in parallel with US1.
3. US3: multi-device, ranges, index tests, bench.
4. Polish: measurements, README, protocol end-to-end check.

## Notes

- `[P]` means different files and no dependency on an incomplete task.
- Commit after each task or logical group. Branch `002-kt1-vanity-hasher` before the first commit; `main` is the default branch.
- The protocol tool must keep its exact behaviour after every task (FR-012). A diff to an existing `.t` expectation is a regression, not an update.
