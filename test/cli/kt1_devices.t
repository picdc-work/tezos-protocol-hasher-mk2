Several devices: one worker per device, each given the seed text, the
index and the stop options. With a GPU, a run on the GPU and the CPU
backend must print the same lines as a run on the CPU backend alone;
without a GPU, the CPU run is repeated, with the same expected output.

  $ native=$(octez-vanity-kt1 --list-devices | awk '$2 == "Native" {print $1; exit}')
  $ gpu=$(octez-vanity-kt1 --list-devices | awk '$2 == "CUDA/PTX" || $2 == "HIP" {print $1; exit}')
  $ run() { octez-vanity-kt1 "$@" '--text=-multi "device"  ' --index 7 abc --start 5 --count 2; }
  $ run --device $native > one.txt 2>/dev/null; echo $?
  0
  $ if [ -n "$gpu" ]; then run --device $gpu --device $native > two.txt 2> two.err; else run --device $native > two.txt 2> two.err; fi; echo $?
  0
  $ sort one.txt | cmp - <(sort two.txt) && echo same
  same
  $ [ -s one.txt ] && mkdump --kt1-check one.txt 7 | sort -u
  ok
  $ tail -1 two.err | cut -d' ' -f1-2
  stopped reason=completed

The text keeps its leading dash, quotes and double space in every worker.

  $ head -1 one.txt | grep -c '"-multi \\"device\\"  [0-9]\{16\}"$'
  1
