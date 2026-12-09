(** The search driver: walks a range of chunks on one device, confirms
    hits on the host, prints matches, handles stop conditions. *)

type stop_reason = Completed | Max_matches | Timeout | Interrupted | Device_error

val reason_name : stop_reason -> string

type outcome = {
  reason : stop_reason;
  next_chunk : int;  (** first chunk not fully covered *)
  tested : int;  (** nonces tested in fully covered chunks *)
  matches : int;
}

val exit_code : stop_reason -> int
(** 0, 3 (device error) or 130 (interrupted). *)

val install_signal_handlers : unit -> unit
(** SIGINT and SIGTERM set a flag checked between launches. *)

type problem = {
  device : Device_search.device;
  describe : (string -> unit) -> unit;
      (** start-up lines between the device line and the target line *)
  target : Target.t;
  prepare : unit -> Device_search.ctx;
  confirm : int64 -> string option;
      (** host check of a device hit: the output line of a match, or [None] *)
}
(** What the search loop needs from each tool (research R9 of feature 002). *)

val protocol_problem : dump:Dump.t -> target:Target.t -> device:Device_search.device -> problem
(** Protocol hash search: lines [<hash> <16 digits>]. *)

val kt1_problem :
  seed:Seed.t -> index:int -> target:Target.t -> device:Device_search.device -> problem
(** KT1 search: lines [<address> <16 digits> <OCaml literal of the seed>]. *)

val run :
  ?max_matches:int ->
  ?timeout:float ->
  ?progress:float ->
  ?label:string ->
  problem:problem ->
  range:Nonce_space.range ->
  out:out_channel ->
  err:out_channel ->
  unit ->
  outcome
(** Prints the start-up summary, the matches (flushed one by one on [out]),
    optional progress records, and the final [stopped ...] line (prefixed
    by [label] if given) on [err]. *)
