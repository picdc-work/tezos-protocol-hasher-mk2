(** Seeds of the KT1 search: the user's fixed text followed by the 16-digit
    nonce of feature 001 (clarification of 2026-12-09). *)

type t = private {text : string; layout : Layout.t}

val make : string -> t
(** Layout of [text ^ "0000000000000000"], digits at [String.length text]
    (suffix 0). *)

val bytes : t -> int64 -> string
(** [text ^ 16 digits]. *)

val literal : string -> string
(** An OCaml string literal denoting exactly these bytes. *)

val blocks : t -> int
(** Number of Blake2b blocks of a seed. *)
