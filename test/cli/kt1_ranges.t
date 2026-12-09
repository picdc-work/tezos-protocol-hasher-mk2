KT1 ranges, instances and resumption, on the CPU backend (one chunk of
10^8 seeds takes about 12 s). Reference: one uninterrupted run over 2
chunks.

  $ octez-vanity-kt1 --cpu --text 'range test ' abc --start 3 --count 2 --progress=1 > all.txt 2> all.err; echo $?
  0
  $ sort all.txt > all.sorted
  $ [ -s all.txt ] && echo nonempty
  nonempty
  $ mkdump --kt1-check all.txt 0 | sort -u
  ok
  $ grep -qE '^progress elapsed=[0-9]+ rate=[0-9]+ tested=[0-9]+ next_chunk=[0-9]+ matches=[0-9]+$' all.err && echo progress
  progress
  $ tail -1 all.err | cut -d' ' -f1-4
  stopped reason=completed next_chunk=5 tested=200000000
  $ cut -d' ' -f2 all.txt | cut -c1-8 | sort -u
  00000003
  00000004

Two ranges of one chunk, and two instances, give the same lines.

  $ octez-vanity-kt1 --cpu --text 'range test ' abc --start 3 --count 1 > r1.txt 2>/dev/null
  $ octez-vanity-kt1 --cpu --text 'range test ' abc --start 4 --count 1 > r2.txt 2>/dev/null
  $ sort r1.txt r2.txt | cmp - all.sorted && echo same
  same
  $ octez-vanity-kt1 --cpu --text 'range test ' abc --start 3 --count 2 --instance 0/2 > split.txt 2>/dev/null
  $ octez-vanity-kt1 --cpu --text 'range test ' abc --start 3 --count 2 --instance 1/2 >> split.txt 2>/dev/null
  $ sort split.txt | cmp - all.sorted && echo same
  same

A run stopped by --timeout resumes from its next_chunk with no gap and no
overlap.

  $ octez-vanity-kt1 --cpu --text 'range test ' abc --start 3 --count 2 --timeout 1 > p1.txt 2> p1.err; echo $?
  0
  $ grep '^stopped' p1.err | cut -d' ' -f1-3
  stopped reason=timeout next_chunk=4
  $ octez-vanity-kt1 --cpu --text 'range test ' abc --start 4 --count 1 > p2.txt 2>/dev/null
  $ sort p1.txt p2.txt | cmp - all.sorted && echo same
  same

Range errors are those of octez-vanity-gpu.

  $ octez-vanity-kt1 --start 100000000 abc
  error: --start 100000000: expected a chunk in [0, 10^8)
  [2]
  $ octez-vanity-kt1 --instance 2/2 abc
  error: --instance "2/2": expected I/N with 0 <= I < N
  [2]
