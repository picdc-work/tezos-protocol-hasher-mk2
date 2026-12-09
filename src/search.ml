type stop_reason = Completed | Max_matches | Timeout | Interrupted | Device_error

let reason_name = function
  | Completed -> "completed"
  | Max_matches -> "max-matches"
  | Timeout -> "timeout"
  | Interrupted -> "interrupted"
  | Device_error -> "device-error"

type outcome = {reason : stop_reason; next_chunk : int; tested : int; matches : int}

let exit_code = function
  | Completed | Max_matches | Timeout -> 0
  | Device_error -> 3
  | Interrupted -> 130

let interrupted = Atomic.make false

let install_signal_handlers () =
  let h = Sys.Signal_handle (fun _ -> Atomic.set interrupted true) in
  Sys.set_signal Sys.sigint h ;
  Sys.set_signal Sys.sigterm h

let human_duration s =
  if s = infinity then "forever"
  else if s < 120. then Printf.sprintf "%.1f s" s
  else if s < 7200. then Printf.sprintf "%.1f min" (s /. 60.)
  else if s < 172800. then Printf.sprintf "%.1f h" (s /. 3600.)
  else Printf.sprintf "%.1f days" (s /. 86400.)

let case_mode_name t =
  match Target.case_mode t with Target.Insensitive -> "case-insensitive" | Sensitive -> "case-sensitive"

type problem = {
  device : Device_search.device;
  describe : (string -> unit) -> unit;
  target : Target.t;
  prepare : unit -> Device_search.ctx;
  confirm : int64 -> string option;
}

let protocol_problem ~dump ~target ~device =
  {
    device;
    describe =
      (fun line ->
        line
          (Printf.sprintf "dump: %s, %d bytes, layout case %s (final block %d bytes)"
             dump.Dump.path dump.length (Dump.case_name dump.layout_case)
             dump.final_block_length));
    target;
    prepare = (fun () -> Device_search.prepare device dump.Dump.layout target);
    confirm =
      (fun n ->
        let hash = Protocol_hash.of_digest (Dump.digest dump n) in
        if Target.matches target hash then Some (hash ^ " " ^ Nonce_space.text n) else None);
  }

let kt1_problem ~seed ~index ~target ~device =
  let layout = seed.Seed.layout in
  let blocks = Seed.blocks seed in
  {
    device;
    describe =
      (fun line ->
        line
          (Printf.sprintf "seed: text %d bytes, seed %d bytes, %d block(s), layout case %s"
             (String.length seed.text) layout.Layout.length blocks
             (Layout.case_name layout.layout_case)) ;
        if blocks > 1 then
          line
            (Printf.sprintf
               "warning: the seed spans %d Blake2b blocks; each candidate costs %s compressions \
                instead of 2"
               blocks
               (match layout.layout_case with
               | Layout.C -> "3"
               | Layout.B when not (Layout.thread_digits_in_final_block layout) -> "2 (plus 1 per thread)"
               | _ -> "2 (plus 1 per chunk on the host)")) ;
        line (Printf.sprintf "index: %d" index));
    target;
    prepare = (fun () -> Device_search.prepare ~family:(Device_search.Kt1 index) device layout target);
    confirm =
      (fun n ->
        let s = Seed.bytes seed n in
        let address = Kt1_hash.address ~seed:s ~index in
        if Target.matches target address then
          Some (address ^ " " ^ Nonce_space.text n ^ " " ^ Seed.literal s)
        else None);
  }

let run ?max_matches ?timeout ?progress ?label ~problem ~range ~out ~err () =
  let prefix = match label with Some l -> l ^ " " | None -> "" in
  let target = problem.target and device = problem.device in
  let rate_per_match = Target.expected_rate target in
  Printf.fprintf err "%sdevice: %s (%s)\n" prefix (Device_search.name device)
    (Device_search.framework device) ;
  problem.describe (fun l -> Printf.fprintf err "%s%s\n" prefix l) ;
  Printf.fprintf err "%starget: %S, %s, %d prefilter interval(s), ~%.3g candidates per match\n%!"
    prefix (Target.name target) (case_mode_name target)
    (Array.length (Target.intervals target)) rate_per_match ;
  if String.length (Target.name target) < 3 then
    Printf.fprintf err "%swarning: target shorter than 3 characters, expect a very large output\n%!" prefix ;
  let ctx = problem.prepare () in
  Printf.fprintf err "%skernel: %s\n%!" prefix (Device_search.describe ctx) ;
  let t0 = Unix.gettimeofday () in
  let tested = ref 0 and matches = ref 0 and covered = ref 0 in
  let last_progress = ref t0 and tested_at_last = ref 0 in
  let reason = ref None in
  let stop r = if !reason = None then reason := Some r in
  let rate_reported = ref false in
  let last_launch = ref 0. in
  let report_rate launch_time =
    rate_reported := true ;
    let rate = float Nonce_space.chunk_size /. launch_time in
    let per_match = rate_per_match /. rate in
    Printf.fprintf err "%srate: %.3g nonces/s, estimated time per match: %s\n%!" prefix rate
      (human_duration per_match) ;
    if per_match > 30. *. 86400. then
      Printf.fprintf err
        "%swarning: target effectively unreachable (~%.3g candidates per match, ~%s per match at \
         this rate)\n%!"
        prefix rate_per_match (human_duration per_match)
  in
  (try
     while !reason = None do
       if !covered >= range.Nonce_space.count then stop Completed
       else if Atomic.get interrupted then stop Interrupted
       else if (match timeout with Some s -> Unix.gettimeofday () -. t0 >= s | None -> false)
       then stop Timeout
       else begin
         let chunk = Nonce_space.nth_chunk range !covered in
         let t_launch = Unix.gettimeofday () in
         let hits = Device_search.run_chunk ctx ~chunk in
         let launch_time = Unix.gettimeofday () -. t_launch in
         List.iter
           (fun n ->
             if !reason = None then
               match problem.confirm n with
               | Some line ->
                   Printf.fprintf out "%s\n%!" line ;
                   incr matches ;
                   (match max_matches with
                   | Some k when !matches >= k -> stop Max_matches
                   | _ -> ())
               | None -> ())
           hits ;
         if !reason = None then begin
           incr covered ;
           tested := !tested + Nonce_space.chunk_size
         end ;
         let now = Unix.gettimeofday () in
         (* the first launch includes JIT compilation and table uploads:
            report the rate of the second one (or of the last one if the
            search stops before) *)
         last_launch := launch_time ;
         if (not !rate_reported) && !covered >= 2 then report_rate launch_time ;
         match progress with
         | Some every when now -. !last_progress >= every ->
             let rate = float (!tested - !tested_at_last) /. (now -. !last_progress) in
             Printf.fprintf err "%sprogress elapsed=%.0f rate=%.0f tested=%d next_chunk=%d matches=%d\n%!"
               prefix (now -. t0) rate !tested
               (Nonce_space.nth_chunk range !covered)
               !matches ;
             last_progress := now ;
             tested_at_last := !tested
         | _ -> ()
       end
     done
   with e ->
     Printf.fprintf err "%serror: device failure: %s\n%!" prefix (Printexc.to_string e) ;
     stop Device_error) ;
  if (not !rate_reported) && !last_launch > 0. then report_rate !last_launch ;
  let reason = Option.get !reason in
  let next_chunk = Nonce_space.nth_chunk range !covered in
  Printf.fprintf err "%sstopped reason=%s next_chunk=%d tested=%d matches=%d\n%!" prefix
    (reason_name reason) next_chunk !tested !matches ;
  {reason; next_chunk; tested = !tested; matches = !matches}
