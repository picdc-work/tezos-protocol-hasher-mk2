open Octez_vanity

module B2 = Digestif.Make_BLAKE2B (struct
  let digest_size = 32
end)

let seed_layout len =
  let text = String.make (len - 16) 't' in
  Layout.make (Bytes.of_string (text ^ String.make 16 '0')) ~digits_offset:(len - 16)

(* research R2: seed lengths and their case / host-penultimate flag *)
let seed_cases () =
  List.iter
    (fun (len, case, host_penultimate) ->
      let l = seed_layout len in
      Alcotest.(check string) (Printf.sprintf "case of L=%d" len) case
        (Layout.case_name l.Layout.layout_case) ;
      Alcotest.(check int) "suffix" 0 l.suffix ;
      if case = "B" then
        Alcotest.(check bool) (Printf.sprintf "host next-to-last for L=%d" len) host_penultimate
          (Layout.thread_digits_in_final_block l))
    [
      (16, "A", false);
      (117, "A", false);
      (128, "A", false);
      (129, "C", false);
      (130, "B", false);
      (133, "B", false);
      (135, "B", false);
      (136, "B", true);
      (140, "B", true);
      (143, "B", true);
      (144, "A", false);
      (160, "A", false);
    ]

(* suffix 4: the dump thresholds F >= 20 (A) and F >= 6 (B) *)
let dump_thresholds () =
  for f = 1 to 128 do
    let len = 1024 + f in
    let b = Bytes.make len 'x' in
    Bytes.blit_string "0000000000000000 *)\n" 0 b (len - 20) 20 ;
    let l = Layout.make b ~digits_offset:(len - 20) in
    let expected = if f >= 20 then "A" else if f >= 6 then "B" else "C" in
    Alcotest.(check string) (Printf.sprintf "F=%d" f) expected (Layout.case_name l.layout_case) ;
    Alcotest.(check int) "suffix" 4 l.suffix
  done

let digest_matches =
  QCheck.Test.make ~count:300 ~name:"Layout.digest = digestif"
    QCheck.(triple (int_range 16 400) (int_range 0 4) int64)
    (fun (len, suffix, n) ->
      let len = max len (16 + suffix) in
      let n = Int64.rem (Int64.abs n) 10_000_000_000_000_000L in
      let b = Bytes.init len (fun i -> Char.chr (33 + (i * 7 mod 90))) in
      let d = len - 16 - suffix in
      let l = Layout.make b ~digits_offset:d in
      let full = Bytes.copy b in
      Bytes.blit_string (Printf.sprintf "%016Ld" n) 0 full d 16 ;
      let expected = B2.(to_raw_string (digest_bytes full)) in
      Layout.digest l n = expected && Layout.digest_full l n = expected)

let rejects () =
  Alcotest.check_raises "digits past the end" (Invalid_argument "Layout.make: digits_offset")
    (fun () -> ignore (Layout.make (Bytes.make 20 '0') ~digits_offset:5))

let tests =
  ( "layout",
    [
      Alcotest.test_case "seed cases" `Quick seed_cases;
      Alcotest.test_case "dump thresholds" `Quick dump_thresholds;
      Alcotest.test_case "rejects bad offsets" `Quick rejects;
    ]
    @ List.map QCheck_alcotest.to_alcotest [digest_matches] )
