(* Address_search.run with [fresh_base], on the real engines: a base gives one
   key at most. The name has one character, so that a launch holds many hits:
   without the rule several keys would come from the first base.

   The engine is wrapped to note, for each confirmed offset, the number of the
   base in use. Checked for tz2 (walk) and tz1 (seeds):
   - every address written comes from a different base;
   - a fresh base is drawn after each match but the last;
   - the bases drawn are all different;
   - the same search without [fresh_base] takes several keys from one base.
   The bases and keys are throwaway values; nothing prints them. *)

open Octez_vanity

let matches_wanted = 4

let device =
  lazy
    (match Sys.getenv_opt "OCTEZ_VANITY_TEST_DEVICE" with
     | None | Some "" -> Device_search.cpu_device ()
     | Some spec -> (
         match Device_search.select spec with
         | Ok ((_, d) :: _) ->
             Printf.printf "TEST-DEVICE %s %s\n%!" (Device_search.framework d) (Device_search.name d) ;
             d
         | Ok [] -> failwith ("OCTEZ_VANITY_TEST_DEVICE: no device for " ^ spec)
         | Error e -> failwith ("OCTEZ_VANITY_TEST_DEVICE: " ^ e)))

let draw scheme =
  match Walk_keys.curve_of scheme with
  | Ok curve -> Address_search.Scalar (Walk_keys.random_scalar curve)
  | Error _ -> Address_search.Seed_base (Seed_keys.random_base ())

let with_dir f =
  let dir = Filename.temp_file "fresh-base" ".d" in
  Sys.remove dir ;
  Unix.mkdir dir 0o700 ;
  Fun.protect
    ~finally:(fun () ->
      Array.iter (fun name -> Sys.remove (Filename.concat dir name)) (Sys.readdir dir) ;
      Unix.rmdir dir)
    (fun () -> f dir)

let lines path = In_channel.with_open_text path In_channel.input_lines

(* Runs the search; returns the addresses written, the base number of every
   confirmed address, and the bases drawn after the first one. *)
let search scheme ~fresh =
  with_dir (fun dir ->
      let target =
        match Target.make ~kind:(Address.target_kind scheme) "a" with Ok t -> t | Error e -> failwith e
      in
      let device = Lazy.force device in
      let drawn = ref [] and confirmed = ref [] in
      let engine = Address_search.make_engine ~scheme ~target ~device (draw scheme) in
      let confirm j =
        let result = engine.confirm j in
        Option.iter (fun (address, _) -> confirmed := (address, List.length !drawn) :: !confirmed) result ;
        result
      in
      let fresh_base =
        if fresh then
          Some
            (fun () ->
              let base = draw scheme in
              drawn := base :: !drawn ;
              base)
        else None
      in
      let out_path = Filename.concat dir "out.txt" in
      let outcome =
        Out_channel.with_open_text out_path (fun out ->
            Out_channel.with_open_text (Filename.concat dir "err.txt") (fun err ->
                Address_search.run ~max_matches:matches_wanted ?fresh_base ~scheme ~target ~device
                  ~engine:{engine with confirm}
                  ~range:(Offset_space.full ~first_chunk:0) ~key_dir:dir ~out ~err ()))
      in
      let written = List.map (fun line -> List.hd (String.split_on_char ' ' line)) (lines out_path) in
      Alcotest.(check int) "matches" matches_wanted outcome.matches ;
      Alcotest.(check int) "addresses printed" matches_wanted (List.length written) ;
      (written, !confirmed, !drawn))

let one_key_per_base scheme () =
  let written, confirmed, drawn = search scheme ~fresh:true in
  let base_numbers = List.map (fun address -> List.assoc address confirmed) written in
  Alcotest.(check int) "every key from a different base" matches_wanted
    (List.length (List.sort_uniq compare base_numbers)) ;
  Alcotest.(check int) "a fresh base after each match but the last" (matches_wanted - 1)
    (List.length drawn) ;
  Alcotest.(check int) "the bases drawn differ" (List.length drawn)
    (List.length (List.sort_uniq compare drawn)) ;
  Printf.printf "FRESH-BASE %s keys=%d bases=%d\n%!" (Address.name scheme) (List.length written)
    (List.length drawn + 1)

let shared_base scheme () =
  let written, confirmed, drawn = search scheme ~fresh:false in
  let base_numbers = List.map (fun address -> List.assoc address confirmed) written in
  Alcotest.(check int) "no base drawn" 0 (List.length drawn) ;
  Alcotest.(check (list int)) "all the keys from the first base" [0] (List.sort_uniq compare base_numbers)

let () =
  ignore (Lazy.force device) ;
  let cases scheme =
    ( Address.name scheme,
      [
        Alcotest.test_case "one key per base" `Quick (one_key_per_base scheme);
        Alcotest.test_case "without fresh_base the keys share the base" `Quick (shared_base scheme);
      ] )
  in
  Alcotest.run "fresh_base" [cases Address.Tz2; cases Address.Tz1]
