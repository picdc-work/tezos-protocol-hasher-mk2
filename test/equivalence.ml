(* Device vs host reference on the same nonces.

   equivalence.exe [--target NAME] [--whole-chunks N] [--reference-chunk]

   Default check: for synthetic dumps of each layout (F = 46: case A,
   F = 15: case B with host next-to-last block, F = 9: case B kernel,
   F = 3: case C) and proto_to_hash.txt when present, run 10^6 nonces of a
   chunk on every available backend (Native, CUDA/PTX, CUDA/C, HIP) and compare
   the raw prefilter hits with the pure-OCaml reference; every hit must also
   satisfy the exact rule when re-hashed through digestif.

   equivalence.exe --kt1 [--whole-chunks N] (feature 002): the same for the
   KT1 kernels, over seeds of 16, 117, 129, 133, 140 and 160 bytes (layout
   cases A one block, A, C, B kernel, B host next-to-last, A two blocks) and
   indices 0 and 2^31 - 1, target "ab". *)

open Octez_vanity

let target_name = ref "pa"

let device_spec = ref None

let dump_path = ref None

let whole_chunks = ref 0

let reference_chunk = ref false

let kt1 = ref false

let failures = ref 0

let synthetic f =
  let line = "(* Vanity nonce: 0000000000000000 *)\n" in
  let st = Random.State.make [|f; 99|] in
  let body = 5 * 128 * 1024 + f - String.length line in
  let s = String.init body (fun _ -> Char.chr (32 + Random.State.int st 90)) ^ line in
  let path = Filename.temp_file (Printf.sprintf "equiv-F%d-" f) ".dump" in
  let oc = open_out_bin path in
  output_string oc s ;
  close_out oc ;
  path

let load path =
  match Dump.load path with Ok d -> d | Error e -> failwith e

let reference_hits dump target ~chunk ~nthreads =
  let acc = ref [] in
  for th = nthreads - 1 downto 0 do
    for lp = 99 downto 0 do
      let n = Nonce_space.make ~chunk ~thread:th ~loop:lp in
      if Target.in_intervals target (Target.top64 (Dump.digest dump n)) then
        acc := n :: !acc
    done
  done ;
  !acc

(* Reference over a whole chunk, split across domains. *)
let reference_chunk_hits dump target ~chunk =
  let nd = 16 in
  let per = 1_000_000 / nd in
  let doms =
    List.init nd (fun i ->
        Domain.spawn (fun () ->
            let acc = ref [] in
            for th = ((i + 1) * per) - 1 downto i * per do
              for lp = 99 downto 0 do
                let n = Nonce_space.make ~chunk ~thread:th ~loop:lp in
                if Target.in_intervals target (Target.top64 (Dump.digest dump n))
                then acc := n :: !acc
              done
            done ;
            !acc))
  in
  List.sort compare (List.concat_map Domain.join doms)

let report label ok =
  Printf.printf "%s %s\n%!" (if ok then "CHECK OK    " else "CHECK FAILED") label ;
  if not ok then incr failures

let exact_ok dump target hits =
  List.for_all
    (fun n -> Target.matches target (Protocol_hash.of_digest (Dump.digest_full dump n)))
    hits

let gpus () =
  let devices =
    match !device_spec with
    | None -> Array.to_list (Device_search.devices ())
    | Some spec -> (
        match Device_search.select spec with
        | Ok ds -> List.map snd ds
        | Error e -> failwith e)
  in
  List.filter Device_search.is_gpu devices

let check_dump label path target =
  let dump = load path in
  let chunk = 12345678 and nthreads = 10_000 in
  let t = Unix.gettimeofday () in
  let expected = reference_hits dump target ~chunk ~nthreads in
  Printf.printf "%s: case %s, F=%d, reference %d hits in %.1fs\n%!" label
    (Dump.case_name dump.layout_case) dump.final_block_length (List.length expected)
    (Unix.gettimeofday () -. t) ;
  let devs = Device_search.cpu_device () :: gpus () in
  List.iter
    (fun dev ->
      let ctx = Device_search.prepare dev dump.layout target in
      let got = Device_search.run_chunk ~nthreads ctx ~chunk in
      report
        (Printf.sprintf "%s on %s [%s]: %d hits" label (Device_search.framework dev)
           (Device_search.mode_name (Device_search.mode ctx)) (List.length got))
        (got = expected && exact_ok dump target got))
    devs

let check_whole_chunks path target n =
  match gpus () with
  | [] -> print_endline "SKIP whole-chunk check: no GPU device"
  | gpu :: _ ->
      let dump = load path in
      let g = Device_search.prepare gpu dump.layout target in
      let c = Device_search.prepare (Device_search.cpu_device ()) dump.layout target in
      for i = 0 to n - 1 do
        let chunk = 4242 + i in
        let a = Device_search.run_chunk g ~chunk in
        let b = Device_search.run_chunk c ~chunk in
        report
          (Printf.sprintf "whole chunk %d: %s %d hits vs Native %d hits" chunk
             (Device_search.framework gpu) (List.length a) (List.length b))
          (a = b)
      done

let check_reference_chunk path target =
  match gpus () with
  | [] -> print_endline "SKIP reference-chunk check: no GPU device"
  | gpu :: _ ->
      let dump = load path in
      let chunk = 777 in
      let a = Device_search.run_chunk (Device_search.prepare gpu dump.layout target) ~chunk in
      let t = Unix.gettimeofday () in
      let b = reference_chunk_hits dump target ~chunk in
      report
        (Printf.sprintf "reference chunk %d (10^8 nonces): %s %d hits vs reference %d hits (%.0fs)"
           chunk (Device_search.framework gpu) (List.length a) (List.length b)
           (Unix.gettimeofday () -. t))
        (a = b)

(* --- KT1 kernels (feature 002) --- *)

let kt1_text len =
  let st = Random.State.make [|len; 2002|] in
  String.init (len - 16) (fun _ -> Char.chr (32 + Random.State.int st 95))

let kt1_reference seed ~index target ~chunk ~nthreads =
  let acc = ref [] in
  for th = nthreads - 1 downto 0 do
    for lp = 99 downto 0 do
      let n = Nonce_space.make ~chunk ~thread:th ~loop:lp in
      let d = Kt1_hash.contract_digest ~seed:(Seed.bytes seed n) ~index in
      if Target.in_intervals target (Target.key Target.Contract d) then acc := n :: !acc
    done
  done ;
  !acc

(* Every hit whose address matches by one host path matches by the other. *)
let kt1_exact_ok seed ~index target hits =
  List.for_all
    (fun n ->
      let s = Seed.bytes seed n in
      Target.matches target (Kt1_hash.address ~seed:s ~index)
      = Target.matches target (Kt1_hash.address_reference ~seed:s ~index))
    hits

let kt1_matches seed ~index target hits =
  List.length
    (List.filter
       (fun n -> Target.matches target (Kt1_hash.address_reference ~seed:(Seed.bytes seed n) ~index))
       hits)

let check_kt1 target =
  let chunk = 7 and nthreads = 5_000 in
  List.iter
    (fun len ->
      let seed = Seed.make (kt1_text len) in
      List.iter
        (fun index ->
          let t = Unix.gettimeofday () in
          let expected = kt1_reference seed ~index target ~chunk ~nthreads in
          let label = Printf.sprintf "KT1 seed L=%d index=%d" len index in
          Printf.printf "%s: case %s, F=%d, reference %d hits (%d matches) in %.1fs\n%!" label
            (Layout.case_name seed.layout.layout_case)
            seed.layout.final_block_length (List.length expected)
            (kt1_matches seed ~index target expected)
            (Unix.gettimeofday () -. t) ;
          List.iter
            (fun dev ->
              let ctx = Device_search.prepare ~family:(Device_search.Kt1 index) dev seed.layout target in
              let got = Device_search.run_chunk ~nthreads ctx ~chunk in
              report
                (Printf.sprintf "%s on %s [%s]: %d hits" label (Device_search.framework dev)
                   (Device_search.mode_name (Device_search.mode ctx)) (List.length got))
                (got = expected && kt1_exact_ok seed ~index target got))
            (Device_search.cpu_device () :: gpus ()))
        [0; 2147483647])
    [16; 117; 129; 133; 140; 160]

let check_kt1_whole_chunks target n =
  match gpus () with
  | [] -> print_endline "SKIP KT1 whole-chunk check: no GPU device"
  | gpu :: _ ->
      let seed =
        Seed.make
          "Once upon a time, the stars of the night sky guided fate, and this is a \
           recollection of those times. "
      in
      let family = Device_search.Kt1 0 in
      let g = Device_search.prepare ~family gpu seed.layout target in
      let c = Device_search.prepare ~family (Device_search.cpu_device ()) seed.layout target in
      for i = 0 to n - 1 do
        let chunk = 4242 + i in
        let a = Device_search.run_chunk g ~chunk in
        let b = Device_search.run_chunk c ~chunk in
        report
          (Printf.sprintf "KT1 whole chunk %d: %s %d hits vs Native %d hits" chunk
             (Device_search.framework gpu) (List.length a) (List.length b))
          (a = b)
      done

let () =
  Arg.parse
    [
      ("--device", Arg.String (fun s -> device_spec := Some s), "D select GPU for checks");
      ("--dump", Arg.String (fun s -> dump_path := Some s), "PATH dump for whole-chunk checks");
      ("--target", Arg.Set_string target_name, "NAME target (default pa)");
      ("--whole-chunks", Arg.Set_int whole_chunks, "N compare N whole chunks GPU vs Native");
      ("--reference-chunk", Arg.Set reference_chunk, " compare one whole chunk GPU vs reference");
      ("--kt1", Arg.Set kt1, " check the KT1 kernels instead (target \"ab\" unless --target)");
    ]
    (fun _ -> ())
    "equivalence.exe [options]" ;
  if !kt1 then begin
    let name = if !target_name = "pa" then "ab" else !target_name in
    let target =
      match Target.make ~kind:Target.Contract name with Ok t -> t | Error e -> failwith e
    in
    if !whole_chunks > 0 then check_kt1_whole_chunks target !whole_chunks else check_kt1 target ;
    if !failures > 0 then (
      Printf.printf "%d check(s) failed\n" !failures ;
      exit 1) ;
    exit 0
  end ;
  let target =
    match Target.make !target_name with Ok t -> t | Error e -> failwith e
  in
  let real = match !dump_path with Some p -> Some p | None -> Fixtures.ref_file "proto_to_hash.txt" in
  let main_dump = match real with Some f -> f | None -> synthetic 46 in
  if !whole_chunks > 0 then check_whole_chunks main_dump target !whole_chunks
  else if !reference_chunk then check_reference_chunk main_dump target
  else begin
    List.iter
      (fun f -> check_dump (Printf.sprintf "synthetic F=%d" f) (synthetic f) target)
      [46; 15; 9; 3] ;
    Option.iter (fun f -> check_dump "proto_to_hash.txt" f target) real
  end ;
  if !failures > 0 then (
    Printf.printf "%d check(s) failed\n" !failures ;
    exit 1)
