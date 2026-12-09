(** Helpers shared by the two executables. Errors are printed on stderr as
    ["error: ..."] and returned as the exit code. *)

val error : ('a, unit, string, unit) format4 -> 'a

val fail : int -> ('a, unit, string, ('b, int) result) format4 -> 'a

val range_of :
  seed:int option ->
  start:int option ->
  count:int option ->
  instance:string option ->
  (Nonce_space.range, int) result
(** [--start/--count/--instance] and the positional SEED (exit 2 on error). *)

val select_devices : cpu:bool -> device:string list -> ((int * Device_search.device) list, int) result
(** [--cpu], [--device] (repeatable) or the best GPU (exit 3 on error). The
    index is [-1] when no [--device] was given. *)

val parse_seed : string -> (int, int) result
(** The optional positional SEED: a non-negative integer (exit 2). *)

val list_devices : unit -> (int, int) result
