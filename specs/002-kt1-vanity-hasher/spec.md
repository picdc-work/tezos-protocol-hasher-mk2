# Feature Specification: GPU Vanity Search for Protocol-Originated KT1 Addresses

**Feature Branch**: `002-kt1-vanity-hasher`

**Created**: 2026-12-09

**Status**: Draft

**Input**: User description: "Dans le protocole, l'addresse d'un KT1 est déterminée par l'opération qui l'origine. Est-ce qu'on serait en mesure de trouver un hash de KT1 avec un préfixe donné sur GPU, à partir de bytes randoms (on peut originer des contrats dnas le protocole, comme le fait CLST par exemple). Regarde dans le code de tezos comment le hash est calculé et propose moi un plan pour implémenter un hasher qui permet de trouver un hash avec un préfixe donné, en utilisant toujours le GPU pour accélérer ça"

## Context *(background from reading tezos/tezos, `src/proto_alpha/lib_protocol`)*

A KT1 address is the base58check encoding of a **contract hash**. The protocol computes it from an **origination nonce** (`origination_nonce.ml`, `contract_hash.ml`):

- The origination nonce is the pair `(operation_hash, origination_index)`. Its binary encoding is the 32 bytes of the operation hash followed by the index as a 4-byte big-endian integer: 36 bytes in all.
- The contract hash is the 20-byte (160-bit) Blake2b digest of those 36 bytes (`Contract_hash.of_nonce`).
- The address is the base58check encoding of the bytes `\002\090\121` followed by the 20-byte digest, with the usual 4-byte checksum (first 4 bytes of a double 256-bit Blake2b digest). It always begins with `KT1` and is 36 characters long.

For an ordinary origination, the operation hash is the hash of a signed operation. A contract that the protocol originates by itself has no such operation, so the protocol makes one up from a constant text:

- **CLST** (`init_storage.ml`, `initialize_accumulator_native_contract`): `operation_hash = Operation_hash.hash_string ["Once upon a time, the stars of the night sky guided fate, …"]`, then the first contract taken from that nonce, with index 0. The source comment there says the text is a placeholder and that something "that produces a better KT1 hash" could be found.
- **Liquidity baking** (`liquidity_baking_migration.ml`, `"Drip, drip, drip."`) and the **bootstrap contracts** (`bootstrap_storage.ml`, `"Un festival de GADT."`) use the same mechanism; bootstrap contracts take successive indices 0, 1, 2… from the same seed.

`Operation_hash.hash_string` is the 32-byte (256-bit) Blake2b digest of the concatenated strings. So, for a protocol-originated contract:

```text
KT1 address = base58check( \002\090\121 ‖ Blake2b-160( Blake2b-256(seed text) ‖ index as 4 bytes, big-endian ) )
```

The seed text is a free string in the protocol source, so the address can be chosen by brute force: try many seed texts until the address spells a name. This is the same kind of search as the protocol vanity nonce of feature 001, with two differences:

1. Each candidate costs two Blake2b compressions instead of one: one for the seed (one 128-byte block if the seed is at most 128 bytes long) and one for the 36-byte origination nonce (always one block). Feature 001 measured about 5.2·10^9 single-compression candidates per second on the reference GPU, so roughly half of that is expected here.
2. The fixed `KT1` prefix leaves the 4th character constrained: with this version byte prefix, it can only be one of `8 9 A B C … W X` (the encodings of the smallest and largest digests are `KT18amZm…` and `KT1XvNYs…`). The name is therefore matched from the 4th character, and a name whose first character cannot appear there is refused.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Find a seed text that gives a KT1 address with a chosen name (Priority: P1)

A protocol developer is adding a contract that the protocol originates itself, as CLST does. They run the tool with a target name (for example `CLST`) and, optionally, a readable text that every seed must start with. The tool uses the GPU, prints every seed it finds whose KT1 address spells the name from the 4th character, together with that address, and keeps searching until a stop condition is reached. The developer copies the printed seed into the protocol source, rebuilds, and the contract is originated at the printed address.

**Why this priority**: This is the whole feature. On its own it replaces the placeholder seed of CLST, and of any future protocol-originated contract, with one that gives a recognisable address.

**Independent Test**: Run the tool with a 3- or 4-character name. Matches must appear within seconds. For each printed line, compute the address from the printed seed with the protocol's own functions (`Operation_hash.hash_string`, `Contract_hash.of_nonce`, `Contract_hash.to_b58check`), or with the tool's verification mode; it must be exactly the printed address.

**Acceptance Scenarios**:

1. **Given** a target name of 1 to 9 base58 characters whose first character can appear in 4th position of a KT1 address, **When** the developer starts the tool, **Then** it prints one line per match, made of the full KT1 address and the seed in a form that can be pasted into an OCaml string literal, and flushes each line immediately.
2. **Given** a printed line, **When** the seed is placed in the protocol source in place of the CLST seed and the protocol is built and activated (for example in a sandbox or a protocol test), **Then** the CLST contract has exactly the printed address.
3. **Given** a target whose first character cannot be the 4th character of a KT1 address (for example `z` in case-sensitive mode, or `0`, which is not a base58 character), **When** the developer starts the tool, **Then** it refuses the target with a message that says why and which characters are possible, and exits with the "invalid input" status.
4. **Given** the tool is running, **When** the developer interrupts it, **Then** it stops cleanly, every match found so far having already been printed.

---

### User Story 2 - Check a seed and see the address it gives (Priority: P2)

A developer or reviewer has a seed text (the one printed by a search, or the one in the protocol today) and wants to know which KT1 address it gives, for a given origination index, without building the protocol.

**Why this priority**: Every result is meant to be pasted into the protocol, so it must be easy to check independently, and reviewers need a way to confirm the address claimed in a merge request.

**Independent Test**: Run the verification mode with the current CLST seed and index 0, and compare with the CLST address the protocol produces today (from a sandbox, a protocol test or an RPC on a test network running that protocol).

**Acceptance Scenarios**:

1. **Given** a seed text and an index (0 by default), **When** the developer runs the verification mode, **Then** the tool prints the operation hash that the protocol derives from the seed and the KT1 address of the contract at that index.
2. **Given** the CLST seed text currently in `init_storage.ml` and index 0, **When** the verification mode is run, **Then** it prints the CLST address that the protocol produces.
3. **Given** the bootstrap seed `"Un festival de GADT."` and indices 0, 1, 2, **When** the verification mode is run, **Then** it prints the addresses of the first three bootstrap contracts that the protocol produces.

---

### User Story 3 - Control the search like the protocol hasher (Priority: P3)

The developer drives a long search the same way as a protocol-hash search: choose the device or use several GPUs, cap the number of matches or the run time, see progress, split the search space between processes, and resume a stopped search where it stopped. They can also target a contract other than the first one of the seed (an index other than 0), as needed by a protocol that originates several contracts from one seed.

**Why this priority**: Short names are found in seconds without any of this. Long names (8–9 characters) take hours, and then device choice, splitting, progress and resumption matter.

**Independent Test**: Run a search over a fixed range with `--count`, stop it, resume it with the reported next position, and check that the union of the two runs prints exactly the matches of one uninterrupted run over the same range.

**Acceptance Scenarios**:

1. **Given** the same options as `octez-vanity-gpu` for device selection, stop conditions, ranges, instances, progress and resumption, **When** they are used with the KT1 search, **Then** they behave as documented for the protocol-hash search.
2. **Given** a stopped search whose last stderr line reports its next position, **When** the search is restarted from that position with the same seed options, **Then** no candidate is tested twice and none is skipped.
3. **Given** an index other than 0, **When** a search is run, **Then** every printed address is the address of the contract at that index for the printed seed.

---

### Edge Cases

- **Seed longer than one Blake2b block**: if the fixed text plus the variable part exceeds 128 bytes, each candidate needs more than two compressions. The tool must still give correct results; it must say on stderr that the search is slower, and why.
- **Fixed text containing characters that need escaping in OCaml** (`"`, `\`, newlines, non-ASCII bytes): the printed seed must be written so that, pasted between double quotes in OCaml source, it denotes exactly the hashed bytes.
- **Seed split across several strings**: `hash_string` concatenates its list, so `["a"; "b"]` and `["ab"]` give the same hash. The tool only needs to produce one string; the verification mode accepts one string.
- **Name of length 0, longer than 9 characters, or containing `0`, `O`, `I` or `l`**: refused, as in the protocol-hash search.
- **Case-insensitive matching**: a letter in the name matches either case where both are base58 characters; the 4th-position check applies to the set of characters the name can match.
- **First character near the ends of the 4th-position range** (`8`, `X`): reachable, but rarer than characters in the middle of the range. The expected number of candidates per match shown at start-up must account for that.
- **No GPU available**: same behaviour as the protocol-hash search (CPU fallback only if requested, otherwise exit with the device-error status).
- **Index wrap-around**: the index is a 32-bit signed integer in the protocol; an index outside `0 … 2^31-1` is refused.

## Clarifications

### Session 2026-12-09

- Q: Form of the variable part of the seed? → A: Fixed-width decimal digits (16 digits) appended to the fixed text.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The tool MUST compute KT1 addresses exactly as the protocol does for a contract it originates itself: 32-byte Blake2b digest of the seed bytes, then 20-byte Blake2b digest of that digest followed by the index as 4 big-endian bytes, then base58check with the 3-byte KT1 prefix.
- **FR-002**: The tool MUST search over seeds made of an optional fixed text given by the user followed by a variable part chosen by the tool, and MUST print, for each match, the full KT1 address and the complete seed.
- **FR-003**: The variable part of the seed MUST be a fixed-width string of 16 decimal digits appended to the fixed text (`0000000000000000` to `9999999999999999`, about 53 bits), so that the seed stays readable in the protocol source, as the protocol vanity nonce does.
- **FR-004**: The tool MUST match the target name against the address from its 4th character on, case-insensitively by default and exactly with `--case-sensitive`, with the same name rules as the protocol-hash search (1 to 9 base58 characters).
- **FR-005**: The tool MUST refuse, before any search, a target that no KT1 address can match at the 4th position, and say which characters are possible there.
- **FR-006**: The tool MUST check every match on the host with an implementation independent from the GPU kernel before printing it, and MUST never print an unverified match.
- **FR-007**: The tool MUST provide a verification mode that, given a seed and an index, prints the derived operation hash and the KT1 address.
- **FR-008**: The tool MUST accept an origination index (default 0) and search for the address of the contract at that index.
- **FR-009**: The tool MUST run the search on a GPU, with the same device selection rules (NVIDIA and AMD, discrete GPUs first, several GPUs, CPU backend on request) as the protocol-hash search.
- **FR-010**: The tool MUST support the protocol-hash search's stop conditions, range and instance splitting, progress reporting, final `stopped …` line and resumption, with the same exit statuses.
- **FR-011**: The tool MUST print at start-up the expected number of candidates per match for the given target and, after the first launches, the estimated time per match.
- **FR-012**: The protocol-hash search MUST keep its current behaviour, interface and performance; the KT1 search is added next to it.
- **FR-013**: The seeds tested by a run MUST be determined only by its options (fixed text, range, instance), so that a search can be split, repeated and resumed.

### Key Entities

- **Seed**: the bytes given to `Operation_hash.hash_string`; made of the user's fixed text followed by 16 decimal digits enumerated by the tool.
- **Origination index**: the position of the contract among those originated from the same seed; 0 for the first one (CLST, liquidity baking), 0, 1, 2… for bootstrap contracts.
- **Origination nonce**: the 36 bytes made of the 32-byte operation hash derived from the seed and the 4-byte index.
- **KT1 address**: the 36-character base58check encoding of the 20-byte contract hash; its first three characters are always `KT1` and its 4th is in `8 … X`.
- **Target name**: the characters to find from the 4th position of the address.
- **Match**: a seed and the address it gives, checked on the host.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: For every printed match, the address computed by the protocol's own functions from the printed seed and index is identical to the printed address (100 % of matches over a test run of at least 1,000 matches).
- **SC-002**: The verification mode gives the CLST, liquidity baking and first three bootstrap contract addresses that the current protocol produces, from their current seeds.
- **SC-003**: On the reference machine of feature 001 (RTX 5070 Ti), the search tests at least 2·10^9 candidates per second when the seed fits in one Blake2b block, that is at least 40 % of the protocol-hash search rate.
- **SC-004**: On the same machine, a case-insensitive 5-character name is found in under 5 seconds including start-up, and a 7-character name in under 2 minutes on average.
- **SC-005**: A search split into several ranges or instances, or stopped and resumed, prints exactly the same set of matches as one uninterrupted run over the same seeds.
- **SC-006**: A developer can go from a target name to a protocol change that originates CLST at a vanity address by following the README, without reading the protocol source.

## Assumptions

- **Scope is protocol-originated contracts only**: contracts whose operation hash the protocol derives from a constant text with `Operation_hash.hash_string`, as for CLST, liquidity baking and bootstrap contracts. Vanity addresses for contracts originated by a user operation are out of scope: their operation hash covers a signed operation, so each candidate would also need a signature, and the address depends on the branch of the block the operation is included in.
- The protocol mechanism (`Origination_nonce.encoding`, `Contract_hash.of_nonce`, `Operation_hash.hash_string`) is the same in the target protocol as in `proto_alpha` at tezos/tezos commit `1612fdcb3ea`. A change to it would need a new version of the tool.
- The tool is part of `octez-vanity-gpu` and reuses its GPU stack, Blake2b and base58 code, device selection, chunked search, multi-device and CLI conventions (feature 001). Whether it is a subcommand or a separate executable is decided in the plan.
- The fixed text plus the variable part fit in 128 bytes by default, so each candidate costs two compressions. The CLST text today is 101 bytes, which leaves room for the 16 digits (117 bytes in all) if it is kept as the fixed text; a fixed text of up to 112 bytes keeps each candidate at two compressions.
- The 4th-position range `8 … X` holds for the KT1 version bytes `\002\090\121` and 20-byte digests; it was computed from the encodings of the smallest and largest possible payloads.
- Expected search times use the feature 001 measurements: about 5.2·10^9 single-compression candidates per second on an RTX 5070 Ti, about 29 times more candidates for each extra case-insensitive character.
- Which address to choose, and the protocol merge request that changes the seed, are the developer's responsibility; the tool only finds and checks seeds.
