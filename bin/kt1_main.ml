(* octez-vanity-kt1: see specs/002-kt1-vanity-hasher/contracts/cli.md *)

open Octez_vanity
open Cmdliner

let fail = Cli_common.fail

let ( let* ) = Result.bind

let check_index index =
  if Kt1_hash.valid_index index then Ok index
  else fail 2 "--index %d: expected an integer in [0, 2147483647]" index

(* --- modes --- *)

let verify seed ~index =
  let* index = check_index index in
  print_endline (Kt1_hash.operation_hash_reference seed) ;
  print_endline (Kt1_hash.address_reference ~seed ~index) ;
  Ok 0

let default_bench_text = String.make 101 'x'

let bench seconds ~text ~cpu ~device =
  let* selected =
    match (cpu, device) with
    | false, [] -> Ok (match Device_search.best_gpu () with Ok d -> [d] | Error _ -> [])
    | _ ->
        let* selected = Cli_common.select_devices ~cpu ~device in
        Ok (List.map snd selected)
  in
  let devices =
    if List.exists (fun d -> Device_search.framework d = "Native") selected then selected
    else selected @ [Device_search.cpu_device ()]
  in
  let seed = Seed.make (Option.value text ~default:default_bench_text) in
  List.iter
    (fun (fw, name, rate) -> Printf.printf "%s %s %.0f\n%!" fw name rate)
    (Bench.run ~prepare:(Bench.kt1 seed) ~seconds devices) ;
  Ok 0

let search ~text ~index ~case_sensitive ~cpu ~max_matches ~timeout ~device ~start ~count
    ~instance ~progress args =
  let* name, seed =
    match args with
    | [name] -> Ok (name, None)
    | [name; seed] ->
        let* s = Cli_common.parse_seed seed in
        Ok (name, Some s)
    | _ -> fail 2 "usage: octez-vanity-kt1 [OPTIONS] NAME [SEED]"
  in
  let* index = check_index index in
  let case_mode = if case_sensitive then Target.Sensitive else Target.Insensitive in
  let* target =
    match Target.make ~case_mode ~kind:Target.Contract name with
    | Ok t -> Ok t
    | Error e -> fail 2 "%s" e
  in
  let text = Option.value text ~default:"" in
  let* range = Cli_common.range_of ~seed ~start ~count ~instance in
  let* devices = Cli_common.select_devices ~cpu ~device in
  match devices with
  | [(_, device)] ->
      Search.install_signal_handlers () ;
      let o =
        Search.run ?max_matches ?timeout ?progress
          ~problem:(Search.kt1_problem ~seed:(Seed.make text) ~index ~target ~device)
          ~range ~out:stdout ~err:stderr ()
      in
      Ok (Search.exit_code o.reason)
  | devices ->
      let opt name = function Some v -> [name ^ "=" ^ v] | None -> [] in
      let common_args =
        [name; "--text=" ^ text; "--index=" ^ string_of_int index]
        @ (if case_sensitive then ["--case-sensitive"] else [])
        @ opt "--timeout" (Option.map string_of_float timeout)
        @ opt "--max-matches" (Option.map string_of_int max_matches)
        @ match progress with Some p -> ["--progress=" ^ string_of_float p] | None -> []
      in
      Ok (Multi_device.run ~exe:Sys.executable_name ~common_args ~devices ~range ~max_matches)

let main args verify_seed bench_seconds text index case_sensitive cpu max_matches timeout list
    device start count instance progress =
  let r =
    if list then Cli_common.list_devices ()
    else
      match (verify_seed, bench_seconds) with
      | Some s, _ -> verify s ~index
      | None, Some s -> bench s ~text ~cpu ~device
      | None, None ->
          search ~text ~index ~case_sensitive ~cpu ~max_matches ~timeout ~device ~start ~count
            ~instance ~progress args
  in
  match r with Ok c | Error c -> c

(* --- arguments --- *)

let args =
  Arg.(value & pos_all string [] & info [] ~docv:"NAME [SEED]"
         ~doc:"Target name (1 to 9 base58 characters, matched from the 4th character of the \
               address), optional seed selecting the starting chunk.")

let verify_seed =
  Arg.(value & opt (some string) None & info ["verify"] ~docv:"SEED"
         ~doc:"Print the operation hash and the KT1 address of the contract originated from \
               $(docv) (the full seed, byte for byte) at $(b,--index).")

let bench_seconds =
  Arg.(value & opt (some float) None & info ["bench"] ~docv:"SECONDS"
         ~doc:"Measure candidates/s on the GPU and on the CPU backend.")

let text =
  Arg.(value & opt (some string) None & info ["text"] ~docv:"TEXT"
         ~doc:"Fixed text placed before the 16 digits of the seed, byte for byte (default: \
               empty; 101 bytes for $(b,--bench)).")

let index =
  Arg.(value & opt int 0 & info ["index"] ~docv:"N"
         ~doc:"Origination index of the contract, in [0, 2^31).")

let case_sensitive =
  Arg.(value & flag & info ["case-sensitive"] ~doc:"Exact comparison instead of case-insensitive.")

let cpu = Arg.(value & flag & info ["cpu"] ~doc:"Use the CPU backend (Native).")

let max_matches =
  Arg.(value & opt (some int) None & info ["max-matches"] ~docv:"K" ~doc:"Stop after K matches.")

let timeout =
  Arg.(value & opt (some float) None & info ["timeout"] ~docv:"SECONDS" ~doc:"Stop after SECONDS.")

let list = Arg.(value & flag & info ["list-devices"] ~doc:"List the compute devices.")

let device =
  Arg.(value & opt_all string [] & info ["device"] ~docv:"D"
         ~doc:"Device index, framework name, or $(b,all-gpus); repeatable.")

let start =
  Arg.(value & opt (some int) None & info ["start"] ~docv:"CHUNK" ~doc:"First chunk, in [0, 10^8). Overrides SEED.")

let count =
  Arg.(value & opt (some int) None & info ["count"] ~docv:"CHUNKS" ~doc:"Number of chunks to search.")

let instance =
  Arg.(value & opt (some string) None & info ["instance"] ~docv:"I/N" ~doc:"Search only slice I of N of the range.")

let progress =
  Arg.(value & opt ~vopt:(Some 10.) (some float) None & info ["progress"] ~docv:"SECONDS"
         ~doc:"Progress records on stderr every SECONDS seconds (default 10).")

let cmd =
  let doc = "GPU vanity search for the KT1 address of a protocol-originated contract" in
  Cmd.v
    (Cmd.info "octez-vanity-kt1" ~doc ~exits:[])
    Term.(
      const main $ args $ verify_seed $ bench_seconds $ text $ index $ case_sensitive $ cpu
      $ max_matches $ timeout $ list $ device $ start $ count $ instance $ progress)

let () =
  let c = Cmd.eval' cmd in
  exit (if c = Cmd.Exit.cli_error then 2 else c)
