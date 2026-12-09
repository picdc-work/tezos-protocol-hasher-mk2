(* Synthetic dumps and an independent protocol-hash oracle (digestif +
   its own base58), used by tests.

   mkdump <F in 1..128> <seed> <out>     dump whose final Blake2b block has F bytes
   mkdump --size <L> <seed> <out>        dump of exactly L bytes
   mkdump --hash <dump> <16 digits>      protocol hash of the dump with that nonce
   mkdump --kt1-address <seed> <index>   KT1 address of a protocol-originated
                                         contract (feature 002)
   mkdump --kt1-check <file> <index>     for each "<address> <digits> <literal>"
                                         line of file: "ok", or what differs *)

let line = "(* Vanity nonce: 0000000000000000 *)\n"

let write_dump len seed out =
  if len < String.length line + 1 then failwith "size too small" ;
  let body = len - String.length line in
  let state = ref (Int64.of_int ((seed * 2654435761) lor 1)) in
  let next () =
    (* xorshift64 *)
    let x = !state in
    let x = Int64.logxor x (Int64.shift_left x 13) in
    let x = Int64.logxor x (Int64.shift_right_logical x 7) in
    let x = Int64.logxor x (Int64.shift_left x 17) in
    state := x ;
    x
  in
  let b = Bytes.create len in
  for i = 0 to body - 1 do
    let r = Int64.to_int (Int64.logand (next ()) 0x3fL) in
    Bytes.set b i (Char.chr (32 + r + if r = 0 then 1 else 0))
  done ;
  Bytes.blit_string line 0 b body (String.length line) ;
  let oc = open_out_bin out in
  output_bytes oc b ;
  close_out oc

module B2 = Digestif.Make_BLAKE2B (struct
  let digest_size = 32
end)

let alphabet = "123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz"

let b58 s =
  let n =
    String.fold_left
      (fun acc c -> Z.add (Z.shift_left acc 8) (Z.of_int (Char.code c)))
      Z.zero s
  in
  let buf = Buffer.create 64 in
  let rec go n =
    if Z.gt n Z.zero then begin
      let q, r = Z.div_rem n (Z.of_int 58) in
      go q ;
      Buffer.add_char buf alphabet.[Z.to_int r]
    end
  in
  go n ;
  Buffer.contents buf

let hash path nonce =
  if String.length nonce <> 16 then failwith "nonce must have 16 digits" ;
  let ic = open_in_bin path in
  let d = really_input_string ic (in_channel_length ic) in
  close_in ic ;
  let d = Bytes.of_string d in
  Bytes.blit_string nonce 0 d (Bytes.length d - 20) 16 ;
  let digest = B2.(to_raw_string (digest_bytes d)) in
  let payload = "\002\170" ^ digest in
  let sha s = Digestif.SHA256.(to_raw_string (digest_string s)) in
  b58 (payload ^ String.sub (sha (sha payload)) 0 4)

module B20 = Digestif.Make_BLAKE2B (struct
  let digest_size = 20
end)

let kt1_address seed index =
  let op = B2.(to_raw_string (digest_string seed)) in
  let i = Bytes.create 4 in
  Bytes.set_int32_be i 0 (Int32.of_int index) ;
  let d = B20.(to_raw_string (digest_string (op ^ Bytes.to_string i))) in
  let payload = "\002\090\121" ^ d in
  let sha s = Digestif.SHA256.(to_raw_string (digest_string s)) in
  b58 (payload ^ String.sub (sha (sha payload)) 0 4)

let kt1_check path index =
  let ic = open_in_bin path in
  (try
     while true do
       let l = input_line ic in
       match Scanf.sscanf l "%s %s %S%!" (fun a d s -> (a, d, s)) with
       | exception _ -> Printf.printf "unparsable: %S\n" l
       | a, d, s ->
           let n = String.length s in
           let a' = kt1_address s index in
           if a <> a' then Printf.printf "address: printed %s, computed %s\n" a a'
           else if n < 16 || String.sub s (n - 16) 16 <> d then
             Printf.printf "digits %s are not the end of the seed\n" d
           else print_endline "ok"
     done
   with End_of_file -> ()) ;
  close_in ic

let () =
  match Array.to_list Sys.argv |> List.tl with
  | ["--hash"; path; nonce] -> print_endline (hash path nonce)
  | ["--kt1-address"; seed; index] -> print_endline (kt1_address seed (int_of_string index))
  | ["--kt1-check"; path; index] -> kt1_check path (int_of_string index)
  | ["--size"; len; seed; out] ->
      write_dump (int_of_string len) (int_of_string seed) out
  | [f; seed; out] ->
      let f = int_of_string f in
      if f < 1 || f > 128 then failwith "F must be in 1..128" ;
      write_dump (1024 + f) (int_of_string seed) out
  | _ ->
      prerr_endline "usage: see header of test/support/mkdump.ml" ;
      exit 2
