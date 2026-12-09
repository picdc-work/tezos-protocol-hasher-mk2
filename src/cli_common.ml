let error fmt = Printf.ksprintf (fun s -> prerr_endline ("error: " ^ s)) fmt

let fail code fmt = Printf.ksprintf (fun s -> error "%s" s ; Error code) fmt

let ( let* ) = Result.bind

let range_of ~seed ~start ~count ~instance =
  let n = Nonce_space.n_chunks in
  let* first_chunk =
    match start with
    | Some s when s < 0 || s >= n -> fail 2 "--start %d: expected a chunk in [0, 10^8)" s
    | Some s -> Ok s
    | None -> Ok (match seed with Some s -> Nonce_space.start_of_seed s | None -> 0)
  in
  let* count =
    match count with
    | Some c when c < 1 || c > n -> fail 2 "--count %d: expected 1 to 10^8 chunks" c
    | Some c -> Ok c
    | None -> Ok n
  in
  let range = {Nonce_space.first_chunk; count} in
  match instance with
  | None -> Ok range
  | Some s -> (
      match Nonce_space.parse_instance s with
      | Ok (i, k) -> Ok (Nonce_space.slice range ~instance:i ~of_:k)
      | Error e -> fail 2 "%s" e)

let select_devices ~cpu ~device =
  if cpu then Ok [(-1, Device_search.cpu_device ())]
  else
    match device with
    | [] -> (
        match Device_search.best_gpu () with Ok d -> Ok [(-1, d)] | Error e -> fail 3 "%s" e)
    | specs ->
        List.fold_left
          (fun acc spec ->
            let* acc = acc in
            match Device_search.select spec with
            | Ok l -> Ok (acc @ List.filter (fun (i, _) -> not (List.mem_assoc i acc)) l)
            | Error e -> fail 3 "%s" e)
          (Ok []) specs

let parse_seed seed =
  match int_of_string_opt seed with
  | Some s when s >= 0 -> Ok s
  | _ -> fail 2 "SEED %S: expected a non-negative integer" seed

let list_devices () =
  List.iter (fun (i, fw, name) -> Printf.printf "%d %s %s\n" i fw name) (Device_search.list_devices ()) ;
  Ok 0
