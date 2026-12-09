open Octez_vanity

let ok ?case_mode n =
  match Target.make ?case_mode n with Ok t -> t | Error e -> Alcotest.fail e

let rejects ?case_mode name fragment () =
  match Target.make ?case_mode name with
  | Ok _ -> Alcotest.failf "%S accepted" name
  | Error e ->
      if not (Astring_like.contains e fragment) then
        Alcotest.failf "message %S does not mention %S" e fragment

let lengths () =
  ignore (ok "p") ;
  ignore (ok "abcdefghi") ;
  rejects "" "1 to 9" () ;
  rejects "abcdefghij" "1 to 9" ()

let intervals_shape () =
  List.iter
    (fun (case_mode, n) ->
      let t = ok ~case_mode n in
      let iv = Target.intervals t in
      if Array.length iv = 0 then Alcotest.failf "no interval for %s" n ;
      Array.iteri
        (fun i (lo, hi) ->
          if lo > hi then Alcotest.fail "lo > hi" ;
          if lo < 0L || hi < 0L then Alcotest.fail "top64 >= 2^63" ;
          if i > 0 && lo <= snd iv.(i - 1) then Alcotest.fail "not sorted/disjoint")
        iv)
    [(Target.Insensitive, "pa"); (Sensitive, "Pa"); (Insensitive, "ushuaia"); (Sensitive, "zzzzzzzzz")]

(* Random digests: any exact match must pass the prefilter. *)
let superset case_mode name () =
  let t = ok ~case_mode name in
  let st = Random.State.make [|42|] in
  let matches = ref 0 and tries = ref 0 in
  while !matches < 200 do
    incr tries ;
    let d = String.init 32 (fun _ -> Char.chr (Random.State.int st 256)) in
    if Target.matches t (Protocol_hash.of_digest d) then begin
      incr matches ;
      if not (Target.in_intervals t (Target.top64 d)) then
        Alcotest.failf "match outside intervals for %s" name
    end
  done

let rate () =
  let t = ok "pa" in
  let st = Random.State.make [|7|] in
  let n = 1_000_000 and hits = ref 0 in
  for _ = 1 to n do
    let d = String.init 32 (fun _ -> Char.chr (Random.State.int st 256)) in
    if Target.in_intervals t (Target.top64 d) then incr hits
  done ;
  let observed = float n /. float !hits in
  let expected = Target.expected_rate t in
  if abs_float (observed -. expected) /. expected > 0.2 then
    Alcotest.failf "expected_rate %.1f vs observed %.1f" expected observed

let lowercased () =
  let t = ok "PaRiS" in
  Alcotest.(check string) "name" "paris" (Target.name t)

(* --- feature 002: address kinds --- *)

(* Intervals of the protocol kind, recorded before Target was generalised:
   (name, case mode, number of intervals, MD5 of "lo-hi;lo-hi;..." in hex). *)
let protocol_fingerprints =
  [
    ("a", Target.Insensitive, 4, "3fde3f524d4b68291be67247951e957b");
    ("pa", Target.Insensitive, 8, "1f14d81105544d4f7ff155c77000eb93");
    ("tezos", Target.Insensitive, 32, "2f3ef8559b841ad197f3203792ecd41d");
    ("PaRZs", Target.Sensitive, 2, "fb2a1d16accb244132e473b0911fe39d");
    ("8", Target.Insensitive, 2, "d406696527b4e4a125d9864c893e6b12");
    ("zzzzzzzzz", Target.Sensitive, 2, "f568e4a2ed2cc81f146bde07ecf5548f");
  ]

let protocol_unchanged () =
  List.iter
    (fun (name, case_mode, n, md5) ->
      match Target.make ~case_mode ~kind:Target.Protocol name with
      | Error e -> Alcotest.fail e
      | Ok t ->
          let iv = Target.intervals t in
          let s =
            String.concat ";"
              (Array.to_list (Array.map (fun (a, b) -> Printf.sprintf "%Lx-%Lx" a b) iv))
          in
          Alcotest.(check int) (name ^ " count") n (Array.length iv) ;
          Alcotest.(check string) (name ^ " intervals") md5 (Digest.to_hex (Digest.string s)))
    protocol_fingerprints

let kt1 ?(case_mode = Target.Insensitive) name =
  match Target.make ~case_mode ~kind:Target.Contract name with
  | Ok t -> t
  | Error e -> Alcotest.fail e

let kt1_refused ?(case_mode = Target.Insensitive) name c () =
  match Target.make ~case_mode ~kind:Target.Contract name with
  | Ok _ -> Alcotest.failf "%S accepted" name
  | Error e ->
      Alcotest.(check string) name
        (Printf.sprintf
           "target %S: the 4th character of a KT1 address is one of 8-9, A-H, J-N, P-X; '%c' \
            cannot appear there"
           name c)
        e

let kt1_accepted () =
  List.iter (fun n -> ignore (kt1 n)) ["clst"; "x"; "8"; "CLST"; "tezos"] ;
  ignore (kt1 ~case_mode:Target.Sensitive "CLST")

let beyond_range () =
  match Target.make ~kind:Target.Contract ~case_mode:Target.Sensitive "Xz" with
  | Ok _ -> Alcotest.fail "KT1Xz accepted"
  | Error e ->
      Alcotest.(check string) "message"
        "target \"Xz\": no address of this kind matches it; they range from KT18am... to KT1XvN..." e

let reachable () =
  Alcotest.(check string) "KT1 4th character" "89ABCDEFGHJKLMNPQRSTUVWX"
    (Target.reachable Target.Contract)

let position () =
  let t = kt1 "clst" in
  Alcotest.(check bool) "KT1Clst" true (Target.matches t "KT1ClstXXXXXXXXXXXXXXXXXXXXXXXXXXXXX") ;
  Alcotest.(check bool) "KT1xClst" false (Target.matches t "KT1xClstXXXXXXXXXXXXXXXXXXXXXXXXXXXX")

(* Names taken from real addresses: the key of every such address must be
   in the intervals of the name (no false negatives). *)
let kt1_sound =
  QCheck.Test.make ~count:2000 ~name:"KT1: address matches => key in intervals"
    QCheck.(triple (string_size_of (Gen.return 20) Gen.char) (int_range 1 4) bool)
    (fun (d, k, sensitive) ->
      let a = Kt1_hash.b58check ~prefix:Kt1_hash.contract_prefix d in
      let name = String.sub a 3 k in
      let case_mode = if sensitive then Target.Sensitive else Target.Insensitive in
      let t = kt1 ~case_mode name in
      Target.matches t a && Target.in_intervals t (Target.key Target.Contract d))

let kt1_rate () =
  let t = kt1 "ab" in
  let st = Random.State.make [|11|] in
  let n = 2_000_000 and hits = ref 0 in
  for _ = 1 to n do
    let d = String.init 20 (fun _ -> Char.chr (Random.State.int st 256)) in
    if Target.in_intervals t (Target.key Target.Contract d) then incr hits
  done ;
  let observed = float n /. float !hits in
  let expected = Target.expected_rate t in
  if abs_float (observed -. expected) /. expected > 0.2 then
    Alcotest.failf "expected_rate %.1f vs observed %.1f" expected observed

let tests =
  ( "target",
    [
      Alcotest.test_case "lengths" `Quick lengths;
      Alcotest.test_case "invalid char 0" `Quick (rejects "paris0" "'0'");
      Alcotest.test_case "valid set in message" `Quick (rejects "paris0" "1-9, A-H, J-N, P-Z, a-k, m-z");
      Alcotest.test_case "sensitive I" `Quick (rejects ~case_mode:Target.Sensitive "Ib" "'I'");
      Alcotest.test_case "sensitive O" `Quick (rejects ~case_mode:Target.Sensitive "aO" "'O'");
      Alcotest.test_case "sensitive l" `Quick (rejects ~case_mode:Target.Sensitive "al" "'l'");
      Alcotest.test_case "insensitive lowercases" `Quick lowercased;
      Alcotest.test_case "intervals shape" `Quick intervals_shape;
      Alcotest.test_case "superset p (insensitive)" `Quick (superset Target.Insensitive "p");
      Alcotest.test_case "superset pa (insensitive)" `Quick (superset Target.Insensitive "pa");
      Alcotest.test_case "superset Pa (sensitive)" `Quick (superset Target.Sensitive "Pa");
      Alcotest.test_case "superset z (sensitive)" `Quick (superset Target.Sensitive "z");
      Alcotest.test_case "expected rate" `Quick rate;
      Alcotest.test_case "protocol intervals unchanged" `Quick protocol_unchanged;
      Alcotest.test_case "KT1 refuses zz (sensitive)" `Quick
        (kt1_refused ~case_mode:Target.Sensitive "zz" 'z');
      Alcotest.test_case "KT1 refuses z (sensitive)" `Quick
        (kt1_refused ~case_mode:Target.Sensitive "z" 'z');
      Alcotest.test_case "KT1 refuses zz (insensitive)" `Quick (kt1_refused "zz" 'z');
      Alcotest.test_case "KT1 accepted names" `Quick kt1_accepted;
      Alcotest.test_case "KT1 reachable 4th characters" `Quick reachable;
      Alcotest.test_case "KT1 name beyond the address range" `Quick beyond_range;
      Alcotest.test_case "KT1 name position" `Quick position;
      Alcotest.test_case "KT1 expected rate" `Quick kt1_rate;
      QCheck_alcotest.to_alcotest kt1_sound;
    ] )
