--verify prints the operation hash of the seed, then the address of the
contract at --index (default 0). Known protocol addresses:

  $ octez-vanity-kt1 --verify 'Drip, drip, drip.' > out.txt; echo $?
  0
  $ wc -l < out.txt
  2
  $ head -1 out.txt | cut -c1
  o
  $ head -1 out.txt | wc -c
  52
  $ tail -1 out.txt
  KT1TxqZ8QtKvLu3V3JH7Gx58n7Co8pgtpQU5

  $ for i in 0 1 2; do octez-vanity-kt1 --verify 'Un festival de GADT.' --index $i | tail -1; done
  KT1QuofAgnsWffHzLA7D78rxytJruGHDe7XG
  KT1CSKPf2jeLpMmrgKquN2bCjBTkAcAdRVDy
  KT1SLWhfqPtQq7f4zLomh8BNgDeprF9B6d2M

The CLST seed of proto_alpha, with its trailing space (the address the
protocol's RPC /chains/main/blocks/head/context/stez/contract_hash returns):

  $ octez-vanity-kt1 --verify 'Once upon a time, the stars of the night sky guided fate, and this is a recollection of those times. ' | tail -1
  KT1WCsbJx996ebZfutAitHYsZ8FUZFsTdaD7

The index is a non-negative int32.

  $ octez-vanity-kt1 --verify x --index=-1
  error: --index -1: expected an integer in [0, 2147483647]
  [2]
  $ octez-vanity-kt1 --verify x --index 2147483648
  error: --index 2147483648: expected an integer in [0, 2147483647]
  [2]
  $ octez-vanity-kt1 --verify x --index 2147483647 | tail -1 | cut -c1-3
  KT1

An empty seed is a valid seed.

  $ octez-vanity-kt1 --verify '' | tail -1 | wc -c
  37
