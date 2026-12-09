(** [--bench]: search throughput per device. *)

val run :
  prepare:(Device_search.device -> Device_search.ctx) ->
  seconds:float ->
  Device_search.device list ->
  (string * string * float) list
(** For each device: (framework, name, candidates per second), measured over
    consecutive whole chunks for about [seconds] after one warm-up launch. *)

val protocol : Dump.t -> Device_search.device -> Device_search.ctx
(** Protocol hash search on the dump, with a 9-character target so that the
    filter cost is realistic. *)

val kt1 : Seed.t -> Device_search.device -> Device_search.ctx
(** KT1 search on the seed, index 0, with a 9-character target. *)
