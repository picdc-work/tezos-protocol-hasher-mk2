type layout_case = A | B | C

type t = {
  data : Bytes.t;
  length : int;
  digits_offset : int;
  suffix : int;
  final_block_length : int;
  final_block_offset : int;
  layout_case : layout_case;
  base_offset : int;
  base_state : int64 array;
}

let case_name = function A -> "A" | B -> "B" | C -> "C"

let make data ~digits_offset =
  let length = Bytes.length data in
  if digits_offset < 0 || digits_offset > length - 16 then
    invalid_arg "Layout.make: digits_offset" ;
  let data = Bytes.copy data in
  let suffix = length - digits_offset - 16 in
  let final_block_length = ((length - 1) mod 128) + 1 in
  let final_block_offset = length - final_block_length in
  let layout_case =
    if final_block_length >= 16 + suffix then A
    else if final_block_length >= 2 + suffix then B
    else C
  in
  let base_offset =
    match layout_case with A -> final_block_offset | B | C -> final_block_offset - 128
  in
  let h = Blake2b.init () in
  for i = 0 to (base_offset / 128) - 1 do
    Blake2b.compress h
      (Blake2b.words_of_block data (i * 128) 128)
      ~t0:(Int64.of_int ((i + 1) * 128))
      ~last:false
  done ;
  {
    data;
    length;
    digits_offset;
    suffix;
    final_block_length;
    final_block_offset;
    layout_case;
    base_offset;
    base_state = h;
  }

let thread_digits_in_final_block l = l.digits_offset + 8 >= l.final_block_offset

let nonce_text n = Printf.sprintf "%016Ld" n

let tail_with_nonce l n =
  let b = Bytes.sub l.data l.base_offset (l.length - l.base_offset) in
  Bytes.blit_string (nonce_text n) 0 b (l.digits_offset - l.base_offset) 16 ;
  b

let with_nonce l n =
  let b = Bytes.copy l.data in
  Bytes.blit_string (nonce_text n) 0 b l.digits_offset 16 ;
  b

let blocks_with_nonce l n =
  let b = tail_with_nonce l n in
  let len = Bytes.length b in
  if len <= 128 then [Blake2b.words_of_block b 0 len]
  else [Blake2b.words_of_block b 0 128; Blake2b.words_of_block b 128 (len - 128)]

let digest l n =
  let h = Array.copy l.base_state in
  let blocks = blocks_with_nonce l n in
  let nb = List.length blocks in
  List.iteri
    (fun i m ->
      let last = i = nb - 1 in
      let t0 = if last then l.length else l.base_offset + (128 * (i + 1)) in
      Blake2b.compress h m ~t0:(Int64.of_int t0) ~last)
    blocks ;
  Blake2b.digest_of_state h

module B2 = Digestif.Make_BLAKE2B (struct
  let digest_size = 32
end)

let digest_full l n = B2.(to_raw_string (digest_bytes (with_nonce l n)))
