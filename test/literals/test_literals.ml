(* Large int64 literals in kernels: values outside [-2^62, 2^62) were
   corrupted by Sarek before 20261205 (quote_int64 went through
   Int64.to_int). Writes them from a kernel on every device. *)

module Vector = Spoc_core.Vector
module Transfer = Spoc_core.Transfer
module Execute = Sarek.Execute

let write_literals =
  [%kernel
    fun (out : int64 vector) ->
      let open Sarek_stdlib.Std in
      let gid = global_thread_id in
      if gid = 0l then begin
        out.(0l) <- 0x8000000000000000L ;
        out.(1l) <- 0x6a09e667f3bcc908L ;
        out.(2l) <- 0xbb67ae8584caa73bL ;
        out.(3l) <- -1L ;
        out.(4l) <- 0x7fffffffffffffffL ;
        out.(5l) <- 0x4000000000000000L
      end]

let expected =
  [|
    0x8000000000000000L;
    0x6a09e667f3bcc908L;
    0xbb67ae8584caa73bL;
    -1L;
    0x7fffffffffffffffL;
    0x4000000000000000L;
  |]

let ir =
  match (snd write_literals).Sarek.Kirc_types.body_ir with
  | Some ir -> ir
  | None -> failwith "kernel without IR"

let () =
  let devices = Octez_vanity.Device_search.devices () in
  let failures = ref 0 in
  Array.iter
    (fun dev ->
      let fw = Octez_vanity.Device_search.framework dev in
      let out = Vector.create Vector.int64 (Array.length expected) in
      for i = 0 to Array.length expected - 1 do
        Vector.set out i 0L
      done ;
      Execute.run_vectors ~device:dev ~ir
        ~args:Execute.[Vec out]
        ~block:(Execute.dims1d 1) ~grid:(Execute.dims1d 1) () ;
      Transfer.flush dev ;
      Array.iteri
        (fun i e ->
          let got = Vector.get out i in
          if got <> e then begin
            incr failures ;
            Printf.printf "FAIL %s literal %d: expected %Lx, got %Lx\n" fw i e got
          end)
        expected ;
      Printf.printf "%s %s: checked\n" fw (Octez_vanity.Device_search.name dev))
    devices ;
  if !failures > 0 then exit 1
