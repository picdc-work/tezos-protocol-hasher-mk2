let contract_prefix = "\002\090\121"

let operation_prefix = "\005\116"

let sha256 s = Digestif.SHA256.(to_raw_string (digest_string s))

let leading_zeros s =
  let rec go i = if i < String.length s && s.[i] = '\000' then go (i + 1) else i in
  go 0

let b58check ~prefix payload =
  let data = prefix ^ payload in
  let full = data ^ String.sub (sha256 (sha256 data)) 0 4 in
  String.make (leading_zeros full) '1' ^ Protocol_hash.b58_encode_z (Protocol_hash.z_of_be full)

let index_bytes i =
  let b = Bytes.create 4 in
  Bytes.set_int32_be b 0 (Int32.of_int i) ;
  Bytes.to_string b

let valid_index i = i >= 0 && i <= 0x7fffffff

let blake2b ~digest_size s =
  let b = Bytes.of_string s in
  let n = Bytes.length b in
  let h = Blake2b.init ~digest_size () in
  if n = 0 then Blake2b.compress h (Array.make 16 0L) ~t0:0L ~last:true
  else begin
    let last = (n - 1) / 128 * 128 in
    for i = 0 to (last / 128) - 1 do
      Blake2b.compress h
        (Blake2b.words_of_block b (i * 128) 128)
        ~t0:(Int64.of_int ((i + 1) * 128))
        ~last:false
    done ;
    Blake2b.compress h (Blake2b.words_of_block b last (n - last)) ~t0:(Int64.of_int n) ~last:true
  end ;
  Blake2b.digest_of_state ~digest_size h

let contract_digest ~seed ~index =
  blake2b ~digest_size:20 (blake2b ~digest_size:32 seed ^ index_bytes index)

let address ~seed ~index = b58check ~prefix:contract_prefix (contract_digest ~seed ~index)

let operation_hash seed = b58check ~prefix:operation_prefix (blake2b ~digest_size:32 seed)

(* --- independent path: digestif, and base58 by repeated byte division --- *)

module B32 = Digestif.Make_BLAKE2B (struct
  let digest_size = 32
end)

module B20 = Digestif.Make_BLAKE2B (struct
  let digest_size = 20
end)

let alphabet = "123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz"

let b58_bytes s =
  let digits = Array.of_list (List.init (String.length s) (fun i -> Char.code s.[i])) in
  let out = Buffer.create 64 in
  let rec loop start =
    if start < Array.length digits then begin
      let rem = ref 0 in
      for i = start to Array.length digits - 1 do
        let acc = (!rem * 256) + digits.(i) in
        digits.(i) <- acc / 58 ;
        rem := acc mod 58
      done ;
      Buffer.add_char out alphabet.[!rem] ;
      let start = ref start in
      while !start < Array.length digits && digits.(!start) = 0 do
        incr start
      done ;
      loop !start
    end
  in
  let z = leading_zeros s in
  loop z ;
  let r = Buffer.contents out in
  String.make z '1' ^ String.init (String.length r) (fun i -> r.[String.length r - 1 - i])

let b58check_reference ~prefix payload =
  let data = prefix ^ payload in
  let c = Digestif.SHA256.(to_raw_string (digest_string (to_raw_string (digest_string data)))) in
  b58_bytes (data ^ String.sub c 0 4)

let address_reference ~seed ~index =
  let op = B32.(to_raw_string (digest_string seed)) in
  b58check_reference ~prefix:contract_prefix B20.(to_raw_string (digest_string (op ^ index_bytes index)))

let operation_hash_reference seed =
  b58check_reference ~prefix:operation_prefix B32.(to_raw_string (digest_string seed))
