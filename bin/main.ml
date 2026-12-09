(* octez-vanity-gpu: see specs/001-gpu-protocol-hasher/contracts/cli.md *)

open Octez_vanity
open Cmdliner

let fail = Cli_common.fail

let ( let* ) = Result.bind

let load_dump path =
  match Dump.load path with Ok d -> Ok d | Error e -> fail 2 "%s" e

(* --- modes --- *)

let verify nonce = function
  | [dump] -> (
      let* dump = load_dump dump in
      match Verify.hash dump nonce with
      | Ok h ->
          print_endline h ;
          Ok 0
      | Error e -> fail 2 "%s" e)
  | _ -> fail 2 "usage: octez-vanity-gpu --verify NONCE DUMP"

let range_of = Cli_common.range_of

let select_devices = Cli_common.select_devices

let bench seconds ~cpu ~device = function
  | [dump] ->
      let* dump = load_dump dump in
      let* selected =
        match (cpu, device) with
        | false, [] ->
            (* Preserve the CPU-only benchmark when no GPU is available. *)
            Ok (match Device_search.best_gpu () with Ok d -> [d] | Error _ -> [])
        | _ ->
            let* selected = select_devices ~cpu ~device in
            Ok (List.map snd selected)
      in
      let cpu_device = Device_search.cpu_device () in
      let devices =
        if List.exists (fun d -> Device_search.framework d = "Native") selected
        then selected
        else selected @ [cpu_device]
      in
      List.iter
        (fun (fw, name, rate) -> Printf.printf "%s %s %.0f\n%!" fw name rate)
        (Bench.run ~prepare:(Bench.protocol dump) ~seconds devices) ;
      Ok 0
  | _ -> fail 2 "usage: octez-vanity-gpu --bench SECONDS DUMP"

let search ~case_sensitive ~cpu ~max_matches ~timeout ~device ~start ~count ~instance ~progress args =
  let* dump, name, seed =
    match args with
    | [dump; name] -> Ok (dump, name, None)
    | [dump; name; seed] -> (
        let* s = Cli_common.parse_seed seed in
        Ok (dump, name, Some s))
    | _ -> fail 2 "usage: octez-vanity-gpu [OPTIONS] DUMP NAME [SEED]"
  in
  let case_mode = if case_sensitive then Target.Sensitive else Target.Insensitive in
  let* target = match Target.make ~case_mode name with Ok t -> Ok t | Error e -> fail 2 "%s" e in
  let* dump_t = load_dump dump in
  let* range = range_of ~seed ~start ~count ~instance in
  let* devices = select_devices ~cpu ~device in
  match devices with
  | [(_, device)] ->
      Search.install_signal_handlers () ;
      let o =
        Search.run ?max_matches ?timeout ?progress
          ~problem:(Search.protocol_problem ~dump:dump_t ~target ~device)
          ~range ~out:stdout ~err:stderr ()
      in
      Ok (Search.exit_code o.reason)
  | devices ->
      let opt name = function Some v -> [name; v] | None -> [] in
      let common_args =
        [dump; name]
        @ (if case_sensitive then ["--case-sensitive"] else [])
        @ opt "--timeout" (Option.map string_of_float timeout)
        @ opt "--max-matches" (Option.map string_of_int max_matches)
        @ match progress with Some p -> ["--progress=" ^ string_of_float p] | None -> []
      in
      Ok
        (Multi_device.run ~exe:Sys.executable_name ~common_args ~devices ~range ~max_matches)

let list_devices = Cli_common.list_devices

let main args verify_nonce bench_seconds case_sensitive cpu max_matches timeout list device start
    count instance progress =
  let r =
    if list then list_devices ()
    else
      match (verify_nonce, bench_seconds) with
      | Some n, _ -> verify n args
      | None, Some s -> bench s ~cpu ~device args
      | None, None ->
          search ~case_sensitive ~cpu ~max_matches ~timeout ~device ~start ~count ~instance
            ~progress args
  in
  match r with Ok c | Error c -> c

(* --- arguments --- *)

let args =
  Arg.(value & pos_all string [] & info [] ~docv:"DUMP NAME [SEED]"
         ~doc:"Protocol dump (octez-protocol-compiler -dump-only), target name (1 to 9 base58 characters), optional seed selecting the starting chunk.")

let verify_nonce =
  Arg.(value & opt (some string) None & info ["verify"] ~docv:"NONCE"
         ~doc:"Print the protocol hash of DUMP with this 16-digit nonce.")

let bench_seconds =
  Arg.(value & opt (some float) None & info ["bench"] ~docv:"SECONDS"
         ~doc:"Measure nonces/s on the GPU and on the CPU backend.")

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
  let doc = "GPU vanity nonce search for Tezos protocol hashes" in
  Cmd.v
    (Cmd.info "octez-vanity-gpu" ~doc ~exits:[])
    Term.(
      const main $ args $ verify_nonce $ bench_seconds $ case_sensitive $ cpu $ max_matches
      $ timeout $ list $ device $ start $ count $ instance $ progress)

let () =
  let c = Cmd.eval' cmd in
  exit (if c = Cmd.Exit.cli_error then 2 else c)
