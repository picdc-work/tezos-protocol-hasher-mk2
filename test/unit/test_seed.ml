open Octez_vanity

let clst =
  "Once upon a time, the stars of the night sky guided fate, and this is a recollection of \
   those times. "

let bytes_of =
  QCheck.Test.make ~count:200 ~name:"bytes = text ^ 16 digits"
    QCheck.(pair (string_size Gen.(0 -- 200)) int64)
    (fun (text, n) ->
      let n = Int64.rem (Int64.abs n) 10_000_000_000_000_000L in
      Seed.bytes (Seed.make text) n = text ^ Printf.sprintf "%016Ld" n)

let literal_roundtrip =
  QCheck.Test.make ~count:500 ~name:"literal lexes back to the bytes"
    QCheck.(string_size_of Gen.(0 -- 200) Gen.char)
    (fun s ->
      let lit = Seed.literal s in
      lit.[0] = '"' && Scanf.sscanf lit "%S%!" Fun.id = s)

let special () =
  List.iter
    (fun s -> Alcotest.(check string) (String.escaped s) s (Scanf.sscanf (Seed.literal s) "%S%!" Fun.id))
    ["\""; "\\"; "a\nb"; "\255\128\000"; "tab\there"; ""]

let clst_seed () =
  let s = Seed.make clst in
  Alcotest.(check int) "text" 101 (String.length clst) ;
  Alcotest.(check int) "seed length" 117 s.layout.Layout.length ;
  Alcotest.(check string) "case" "A" (Layout.case_name s.layout.layout_case) ;
  Alcotest.(check int) "blocks" 1 (Seed.blocks s) ;
  Alcotest.(check int) "blocks of a 129-byte seed" 2 (Seed.blocks (Seed.make (String.make 113 'x')))

let tests =
  ( "seed",
    [Alcotest.test_case "special characters" `Quick special; Alcotest.test_case "CLST" `Quick clst_seed]
    @ List.map QCheck_alcotest.to_alcotest [bytes_of; literal_roundtrip] )
