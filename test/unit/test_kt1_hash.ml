open Octez_vanity

(* "<index> <address> <OCaml literal>" lines of test/vectors/kt1.txt *)
let vectors () =
  let ic = open_in_bin "../vectors/kt1.txt" in
  let rec go acc =
    match input_line ic with
    | exception End_of_file ->
        close_in ic ;
        List.rev acc
    | l when String.length l = 0 || l.[0] = '#' -> go acc
    | l -> go (Scanf.sscanf l "%d %s %S" (fun i a s -> (i, a, s)) :: acc)
  in
  go []

let known () =
  let v = vectors () in
  Alcotest.(check bool) "at least 5 vectors" true (List.length v >= 5) ;
  List.iter
    (fun (index, expected, seed) ->
      Alcotest.(check string) (Printf.sprintf "%S %d" seed index) expected
        (Kt1_hash.address ~seed ~index) ;
      Alcotest.(check string) (Printf.sprintf "reference %S %d" seed index) expected
        (Kt1_hash.address_reference ~seed ~index))
    v

let operation_hash () =
  let h = Kt1_hash.operation_hash "Drip, drip, drip." in
  Alcotest.(check int) "length" 51 (String.length h) ;
  Alcotest.(check char) "prefix" 'o' h.[0] ;
  Alcotest.(check string) "reference" h (Kt1_hash.operation_hash_reference "Drip, drip, drip.")

let valid_index () =
  List.iter
    (fun (i, ok) -> Alcotest.(check bool) (string_of_int i) ok (Kt1_hash.valid_index i))
    [(0, true); (1, true); (2147483647, true); (-1, false); (2147483648, false)]

let gen =
  QCheck.(pair (string_size Gen.(0 -- 300)) (int_range 0 2147483647))

let paths_agree =
  QCheck.Test.make ~count:300 ~name:"address = address_reference" gen (fun (seed, index) ->
      Kt1_hash.address ~seed ~index = Kt1_hash.address_reference ~seed ~index)

let shape =
  QCheck.Test.make ~count:300 ~name:"36 characters, KT1 prefix" gen (fun (seed, index) ->
      let a = Kt1_hash.address ~seed ~index in
      String.length a = 36 && String.sub a 0 3 = "KT1")

let tests =
  ( "kt1_hash",
    [
      Alcotest.test_case "known addresses" `Quick known;
      Alcotest.test_case "operation hash" `Quick operation_hash;
      Alcotest.test_case "valid index" `Quick valid_index;
    ]
    @ List.map QCheck_alcotest.to_alcotest [paths_agree; shape] )
