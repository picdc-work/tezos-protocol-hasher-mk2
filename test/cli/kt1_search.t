KT1 search on the CPU backend: every printed line is an address, its 16
digits and the full seed as an OCaml literal, checked independently.

  $ octez-vanity-kt1 --cpu --text 'test seed ' a --start 0 --count 1 --max-matches 3 > out.txt 2> err.txt; echo $?
  0
  $ wc -l < out.txt
  3
  $ mkdump --kt1-check out.txt 0
  ok
  ok
  ok
  $ cut -c1-4 out.txt | sort -u | grep -c -v -E '^KT1[Aa]$'
  0
  [1]
  $ grep -c '"test seed [0-9]\{16\}"$' out.txt
  3
  $ tail -1 err.txt | cut -d' ' -f1-2
  stopped reason=max-matches

The start-up summary describes the seed and the index.

  $ grep -E '^(seed|index):' err.txt
  seed: text 10 bytes, seed 26 bytes, 1 block(s), layout case A
  index: 0

Targets that no KT1 address can match are refused before any search.

  $ octez-vanity-kt1 --cpu --case-sensitive zz
  error: target "zz": the 4th character of a KT1 address is one of 8-9, A-H, J-N, P-X; 'z' cannot appear there
  [2]
  $ octez-vanity-kt1 --cpu 0abc
  error: target "0abc": character '0' cannot appear in a base58 hash (valid: 1-9, A-H, J-N, P-Z, a-k, m-z)
  [2]

Every printed match gives the same address through --verify.

  $ while read a d lit; do s=${lit#\"}; s=${s%\"}; [ "$(octez-vanity-kt1 --verify "$s" | tail -1)" = "$a" ] && echo same; done < out.txt
  same
  same
  same

The index selects another contract of the same seed.

  $ octez-vanity-kt1 --cpu --text 'test seed ' a --index 5 --start 0 --count 1 --max-matches 2 > i5.txt 2>/dev/null
  $ mkdump --kt1-check i5.txt 5
  ok
  ok
  $ octez-vanity-kt1 --cpu --text 'test seed ' a --index 2147483647 --start 0 --count 1 --max-matches 2 > imax.txt 2>/dev/null
  $ mkdump --kt1-check imax.txt 2147483647
  ok
  ok
  $ mkdump --kt1-check i5.txt 0 | grep -c '^address:'
  2
