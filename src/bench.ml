let target ~kind name =
  match Target.make ~case_mode:Target.Sensitive ~kind name with
  | Ok t -> t
  | Error e -> failwith e

let protocol dump =
  let t = target ~kind:Target.Protocol "zzzzzzzzz" in
  fun dev -> Device_search.prepare dev dump.Dump.layout t

let kt1 seed =
  let t = target ~kind:Target.Contract "Mzzzzzzzz" in
  fun dev -> Device_search.prepare ~family:(Device_search.Kt1 0) dev seed.Seed.layout t

let run ~prepare ~seconds devices =
  List.map
    (fun dev ->
      let ctx = prepare dev in
      ignore (Device_search.run_chunk ctx ~chunk:0) ;
      let t0 = Unix.gettimeofday () in
      let n = ref 0 in
      while !n = 0 || Unix.gettimeofday () -. t0 < seconds do
        incr n ;
        ignore (Device_search.run_chunk ctx ~chunk:!n)
      done ;
      let dt = Unix.gettimeofday () -. t0 in
      ( Device_search.framework dev,
        Device_search.name dev,
        float (!n * Nonce_space.chunk_size) /. dt ))
    devices
