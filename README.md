# octez-vanity-gpu

GPU vanity nonce search for Tezos protocol hashes on NVIDIA CUDA and AMD HIP. It is a drop-in replacement for the CPU [tezos-protocol-hasher](https://github.com/mathiasbourgoin/tezos-protocol-hasher) used during protocol releases. It is written in OCaml, and its GPU kernels use the [Sarek](https://github.com/mathiasbourgoin/Sarek) DSL.

Given the dump produced by `octez-protocol-compiler -dump-only`, it searches the 10^16 values of the 16-digit `(* Vanity nonce: … *)` for protocol hashes whose characters, from the 3rd on, spell a name. Every result is checked on the host before it is printed.

## Use in a protocol release

`scripts/proto_manager.sh` dumps the protocol to `proto_to_hash.txt` and suggests a command for the C hasher. Use this instead:

```sh
octez-vanity-gpu proto_to_hash.txt <label>
# PsUshuai9QapM5TGj1JpuVGkdxz5GykdnEvS6Rh8SUVrARvZLCY 0822971470637657
```

The output format is the C hasher's: `<hash> <16 digits>`, one line per match. Paste a nonce back into the script, which recomputes the hash with `octez-protocol-compiler -hash-only`. The suggested `seq 1 8 | parallel … <hasher> proto_to_hash.txt <label>` form also works, with each SEED selecting a different starting chunk, but a single process is enough on one GPU.

## Step by step: dump a protocol, then find a hash prefix

These steps do by hand what `proto_manager.sh` does. They run from the root of a tezos/tezos checkout, with `P` set to the protocol's `lib_protocol` directory, for example `P=src/proto_alpha/lib_protocol`. They modify `main.ml` and `TEZOS_PROTOCOL`, so work on a branch or in a worktree.

**1. Set the nonce to a placeholder.** The last line of `$P/main.ml` is the nonce comment. It must hold exactly 16 digits, because the hash covers the length of the file. Replace whatever is there (`TBD` or an older nonce) with zeros:

```sh
sed -i 's/(\* Vanity nonce: .* \*)/(* Vanity nonce: 0000000000000000 *)/' $P/main.ml
tail -1 $P/main.ml          # (* Vanity nonce: 0000000000000000 *)
```

**2. Dump the protocol.** This writes the exact bytes whose Blake2b digest is the protocol hash. `main.ml` comes last, so the file ends with the nonce line:

```sh
./octez-protocol-compiler -dump-only $P > proto_to_hash.txt
tail -c 38 proto_to_hash.txt    # (* Vanity nonce: 0000000000000000 *)
```

The compiler must be built from the same checkout as the protocol. An older binary fails with `unexpected environment version`; rebuild it with `make octez-protocol-compiler`.

**3. Search.** Every hash starts with `P`, and its second character depends on the hash prefix (`r`, `s`, `t`…), so you cannot choose it. The name is therefore matched from the **3rd character** on. The comparison ignores case unless you pass `--case-sensitive`. The name can have 1 to 9 base58 characters; `0`, `O`, `I` and `l` cannot appear in a hash.

```sh
octez-vanity-gpu proto_to_hash.txt tezos --max-matches 3
# PsteZoSCYmXQSR1bU87CCnPqrx4Yv6tyBKh5tE19c22QQxjvmCC 0000000001738972
# PsTeZossQKNfGdHQhTZRuYTFJZrNaxbvnKh7Y3zNyyvor3cTV4s 0000000113530637
# PrtEZosnBmTP6zgYMewqzjvPQog3cTEbMN6VQrdJqfK7ZonwrYR 0000000148427169
```

At start-up, stderr shows the expected number of candidates per match and, after the first launches, the estimated time per match. Each extra character costs about 29 times more in the default mode. On an RTX 5070 Ti, a 5-character name takes about a second (mostly start-up), 7 characters about 10 seconds, and 9 characters about an hour and a half. For a long search, add `--progress`. If you stop it, restart with `--start <next_chunk>`, where `next_chunk` is given by the last `stopped …` line, to continue where it stopped.

**4. Put the chosen nonce in `main.ml` and check the hash.** `octez-protocol-compiler -hash-only` must print exactly the hash printed by the search:

```sh
nonce=0000000001738972
sed -i "s/(\* Vanity nonce: [0-9]\{16\} \*)/(* Vanity nonce: $nonce *)/" $P/main.ml
./octez-protocol-compiler -hash-only $P
# PsteZoSCYmXQSR1bU87CCnPqrx4Yv6tyBKh5tE19c22QQxjvmCC
```

`octez-vanity-gpu --verify $nonce proto_to_hash.txt` gives the same hash without touching `main.ml`.

**5. Record the hash in `TEZOS_PROTOCOL`.** The protocol does not compile while the stored hash differs from the computed one:

```sh
h=$(./octez-protocol-compiler -hash-only $P)
sed -i "s/\"hash\": \"[^\"]*\"/\"hash\": \"$h\"/" $P/TEZOS_PROTOCOL
```

The rest of a release (renaming `proto_<N>` to `proto_<N>_<short hash>`, updating references) is done by `scripts/proto_manager.sh`.

## KT1 addresses of protocol-originated contracts

The protocol originates some contracts itself (CLST, liquidity baking, the bootstrap contracts). Their address comes from a constant text in the protocol source: the operation hash is `Operation_hash.hash_string [text]`, and the address of the contract with origination index `i` (0 for the first one) is

```text
KT1… = base58check(\002\090\121 ‖ Blake2b-160(Blake2b-256(text) ‖ i as 4 big-endian bytes))
```

`octez-vanity-kt1` searches for a text that gives an address spelling a name. The text is the fixed text you give, followed by 16 decimal digits, so it stays readable in the source. Every result is checked on the host before it is printed.

**1. Search.** Give the text the seed must start with, and the name. The name is matched from the **4th character**: `KT1` is fixed and the 4th character can only be one of `8-9, A-H, J-N, P-X`, so a name starting with another character is refused. Quote the text so that the shell keeps its spaces:

```sh
CLST='Once upon a time, the stars of the night sky guided fate, and this is a recollection of those times. '
octez-vanity-kt1 --text "$CLST" clst --max-matches 3
# KT1CLsTfzJZw29xnv2TwrLJm9Z2wMsHfgCE7 0000000000477691 "Once upon a time, … of those times. 0000000000477691"
```

Each line is the address, the 16 digits, and the whole seed as an OCaml string literal.

**2. Check.** `--verify` prints the operation hash and the address of any seed, without a GPU:

```sh
octez-vanity-kt1 --verify "${CLST}0000000000477691" | tail -1
# KT1CLsTfzJZw29xnv2TwrLJm9Z2wMsHfgCE7
```

**3. Paste the literal** in the protocol source, in place of the current text (for CLST, `initialize_accumulator_native_contract` in `src/proto_alpha/lib_protocol/init_storage.ml`).

**4. Confirm** with the protocol. For CLST, in a mockup of the rebuilt protocol: `octez-client --mode mockup --base-dir <dir> rpc get /chains/main/blocks/head/context/stez/contract_hash`.

`--index N` searches the address of the N-th contract originated from the seed (bootstrap contracts use 0, 1, 2…). The other options are those of `octez-vanity-gpu`: `--case-sensitive`, `--max-matches`, `--timeout`, `--start/--count/--instance`, `--progress`, `--device`, `--cpu`, `--list-devices`, `--bench SECONDS [--text TEXT]`. The full contract is in [specs/002-kt1-vanity-hasher/contracts/cli.md](specs/002-kt1-vanity-hasher/contracts/cli.md).

Each candidate costs two Blake2b compressions (the seed, then the contract hash) when the seed fits in one 128-byte block, i.e. a text of at most 112 bytes; the CLST text has 101. On an RTX 5070 Ti this is 2.66·10^9 candidates/s: a 5-character name takes under half a second, 7 characters about 10 s, 8 about 5 minutes and 9 about 3 hours. Longer texts still work, with the slower layouts of `octez-vanity-gpu` (down to 1.7·10^9/s); the start-up summary says when. Measurements: [benchmarks.md](specs/002-kt1-vanity-hasher/benchmarks.md).

## Modes and options

| Command | Effect |
|---|---|
| `octez-vanity-gpu DUMP NAME [SEED]` | Search, on the best GPU by default. |
| `--case-sensitive` | Exact comparison. The default is case-insensitive, as in the C hasher. |
| `--max-matches K`, `--timeout S` | Stop conditions. |
| `--start C --count N`, `--instance I/N` | Search the chunks `[C, C+N)`, or slice `I` of `N`. A chunk is 10^8 nonces. |
| `--progress[=S]` | Progress records on stderr. |
| `--device D` (repeatable), `all-gpus`, `--cpu`, `--list-devices` | Device selection. Several devices run one process each. |
| `--verify NONCE DUMP` | Prints the hash for that nonce (digestif over the full dump). |
| `--bench S DUMP` | Nonces/s on the GPU and on the CPU backend. |

Diagnostics go to stderr. The last line is always `stopped reason=… next_chunk=… tested=… matches=…`. To resume a stopped search, use `--start <next_chunk>` with the remaining `--count`.

Exit status: 0 on success, 2 for invalid input, 3 for no device or a device error, 130 when interrupted.

On AMD with ROCm/HIP installed, use `--device HIP` (or select an index from
`--list-devices`). Automatic selection prefers CUDA/PTX, then CUDA/C, then HIP,
and discrete GPUs before integrated ones. `--device all-gpus` includes discrete
HIP GPUs as well as CUDA/PTX devices; an integrated GPU (marked `[integrated]`
by `--list-devices`) is only used when selected by its index or when it is the
only GPU. This build
does not register OpenCL, Vulkan or Metal backends.

The full contract is in [specs/001-gpu-protocol-hasher/contracts/cli.md](specs/001-gpu-protocol-hasher/contracts/cli.md).

## Performance

Measured on 2026-11-17 with an RTX 5070 Ti and a Ryzen 7 5700X3D (8 cores, 16 threads):

| Implementation | nonces/s | vs C hasher |
|---|---|---|
| C hasher, 16 processes | 3.75·10^6 | 1× |
| `--cpu` (Sarek Native backend, 16 threads) | 2.2·10^7 | 6× |
| GPU, dump layout case A (85 % of dumps) | 5.18·10^9 | 1,380× |
| GPU, case B (11 %) | 4.80–4.83·10^9 | 1,280× |
| GPU, case C (4 %, two compressions per nonce) | 2.41·10^9 | 640× |

A 7-character target (`ushuaia`) gives its first match in 2.5–10.5 s. A 9-character target takes about an hour and a half, against about three months with the C hasher on this machine.

The layout case depends on where the nonce falls relative to Blake2b's 128-byte blocks. See [research.md](specs/001-gpu-protocol-hasher/research.md), decision R2.

The GPU assessment, including AMD trials that did not justify changing the
production kernels or launch defaults, is documented in
[gpu-optimization.md](specs/001-gpu-protocol-hasher/gpu-optimization.md).

## Build

Sarek is not in the opam repository. The package pins `spoc`, `sarek`, `sarek-cuda` and `sarek-hip` to a fixed commit of [its git repository](https://github.com/mathiasbourgoin/Sarek) (`pin-depends` in `octez-vanity-gpu.opam.template`), so no local clone is needed:

```sh
opam switch create . ocaml-base-compiler.5.4.0 --no-install
eval $(opam env --switch=. --set-switch)
opam install . --deps-only --with-test -y
dune build            # binaries: octez-vanity-gpu (bin/main.exe), octez-vanity-kt1 (bin/kt1_main.exe)
```

To build against a local Sarek checkout instead, pin it before the `opam install` step: `for p in spoc sarek sarek-cuda sarek-hip; do opam pin add -n -y $p <path to Sarek>; done`.

## Tests

```sh
dune test                                      # unit, layouts 1..128, CLI cram tests (~2 min)
dune exec test/equivalence.exe                 # device == reference, every kernel and backend
dune exec test/equivalence.exe -- --whole-chunks 2      # selected GPU == Native on 2·10^8 nonces
dune exec test/equivalence.exe -- --reference-chunk     # selected GPU == reference on 10^8 nonces (~2 min)
dune exec test/equivalence.exe -- --kt1                 # KT1 kernels == reference, 6 seed lengths, every backend
```

Some ground truth lives outside the repository and is found through two environment variables, which have no default:

- `HASHER_REF_DIR`: a checkout of the C hasher, with its `proto.txt` and `proto_to_hash.txt` dumps;
- `TEZOS_DIR`: a tezos/tezos checkout with a built `octez-protocol-compiler`, from which the released protocols are dumped.

Tests that need these files skip when the variable is unset or the files are missing.

## Layout

- `gen/gen_kernel.ml` generates `src/kernels.ml`: fully unrolled Blake2b kernels, three for protocol hashes and three for KT1 addresses.
- `src/`: library `octez_vanity` (`layout`, `dump`, `seed`, `blake2b`, `protocol_hash`, `kt1_hash`, `target`, `nonce_space`, `device_search`, `search`, `multi_device`, `verify`, `bench`, `cli_common`).
- `bin/main.ml`, `bin/kt1_main.ml`: the two command-line interfaces, `octez-vanity-gpu` and `octez-vanity-kt1`.
- `specs/001-gpu-protocol-hasher/`, `specs/002-kt1-vanity-hasher/`: spec, plan, research, data model, contract, tasks.
- `prototype/`: the throughput prototype that validated the approach ([prototype/README.md](prototype/README.md)).
