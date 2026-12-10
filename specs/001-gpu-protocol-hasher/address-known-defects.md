# Address search: known defects

Defects of `octez-vanity-gpu --address` that are still open. They come from the independent review of 2026-11-17 and from the review of pull request 5 (2026-11-19). None produces a wrong key or exposes a secret: every reported address is derived on the host from the key that is written. Each entry says what was observed, what it costs, and a possible fix.

"Confirmed" means a reviewer reproduced it; "plausible" means it follows from the code and was not reproduced.

## Search

1. **The tz1 kernel is wrong on the CUDA/C backend.** Confirmed by the reviewer of pull request 5 on an RTX 5070 Ti: `OCTEZ_VANITY_TEST_DEVICE=CUDA/C walk_tz1.exe` fails on its first case, and a 15-second search of `abc` found 2212 matches against 4368 on CUDA/PTX. About half of the matches are lost silently. The cause is not known: it was not investigated on a GPU. tz2, tz3 and tz4 pass on CUDA/C. HIP was not checked. Until it is fixed, the command line refuses tz1 on CUDA/C and HIP (`Address_search.check_backend`); the kernel test can still be run there to check a fix.

2. **A hand-chosen base key near 0 or near the group order loses batches** (tz2, tz3, tz4). Confirmed. A base-key file accepts any scalar in `[1, n-1]`. The walk adds table points `i·G` to the thread base points; when a base point equals plus or minus a table point, the batched inversion meets a zero and the whole batch of 256 offsets is wrong. Its hits fail the host confirmation, so the batch is missed silently. With a base drawn from `/dev/urandom` the probability is about 2^-240 per batch; with base `1`, the first batch of chunk 0 is always missed. Fix: refuse a base within 2^64 of 0 or of `n`, or print a warning.

3. **Host confirmation limits the rate of short names.** Measured by the reviewer of pull request 5: tz2 with `abc` drops to 2.0·10^7 offsets/s, against 2.6·10^8 with 5 characters, because each hit costs a single-threaded scalar multiplication on the host. Without a base-key file the rate of short names is lower still, by design: a base gives one key, so a key costs one chunk and one new set of base points.

4. **The tz1 rate is below what the hardware allows.** A prototype on the branch `archive/vanity-keys-prototype` reaches 4.45·10^7 seeds/s on an RTX 5070 Ti, 3.8 times the rate of this kernel (1.15·10^7), with field arithmetic in radix 2^25.5 as straight-line code and one inversion per key by an addition chain.

## Files

5. **An existing key file is accepted whatever its mode.** Confirmed. When `<address>.key` already holds the same key, the match is reported as `already found` and the file is left as it is: a file that someone made `0644` stays `0644`, with no warning. Fix: warn, or refuse, when the mode is wider than `0600`.

6. **`already found` goes to stderr only.** Plausible. A consumer that read stdout and died after the key file was written does not see that address again when the search is resumed. The name of the file still gives it.

7. **The writability probe can collide with a leftover.** Plausible. The probe file is `.octez-vanity-probe-<pid>`. A leftover from a killed process with the same PID makes the directory look not writable (exit status 2). The probe does not detect a full disk or a quota; a write that fails later stops the search with exit status 4 and removes the partial file.

8. **The default key directory is the current directory.** By design, but a search with a 1 or 2 character name and a base-key file writes one key file per match, possibly thousands, where the command was started. Use `--key-dir`.

9. **The warning about linked keys is not printed when a range is given.** With `--base-key-file` and `--start` or `--count`, the warning is left out, because the child processes of a multi-device search are started that way and would each repeat it. A user who gives a range by hand does not see it.

## Code and tests

10. **The field primes are written in three places** (`src/curve_ref.ml`, `src/field_run.ml`, `gen/field_emit.ml`) and no test compares them directly. A mismatch would fail the kernel tests against the host reference, so it would not go unnoticed, but a direct equality test would say where.

11. **`Multi_device.run` is long** (about 150 lines), above the 50-line limit used elsewhere in the project.

## Fixed since the first version of this list

- A key-file error in a child of a multi-device search was reported as a device error (exit status 3): the parent now reports `reason=key-file-error` and exits with status 4.
- The base-key file was not created atomically: it is now written to a temporary file and linked to its final name.
- Keys found by one run were linked: without a base-key file a base now gives one key at most, and with one a warning is printed.

## Not verified

- A search on two GPUs at once. The reviewer of pull request 5 ran CUDA/PTX and the Native backend together, with and without a base-key file.
- Address kernels on HIP. On CUDA/C, tz2, tz3 and tz4 pass and tz1 fails (defect 1).
- The changes made after the review of pull request 5 (one key per base, exit status 4 of the parent, atomic base-key file) on a GPU: they were run on the Native backend only.
- Mutation testing of the test suite, apart from one hand-made mutation of the one-key-per-base rule, which the test `test/walk/fresh_base` detects.

Verified by the reviewer of pull request 5: 20 generated keys (5 per scheme) imported with `octez-client import secret key`, all addresses equal.
