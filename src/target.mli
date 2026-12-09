(** The name searched for in protocol hashes (feature 001) or KT1 addresses
    (feature 002). *)

type case_mode = Insensitive | Sensitive

type kind =
  | Protocol  (** protocol hash: [P…], name from the 3rd character *)
  | Contract  (** KT1 address: name from the 4th character *)

type t

val make : ?case_mode:case_mode -> ?kind:kind -> string -> (t, string) result
(** 1 to 9 characters. [Insensitive] (default) lowercases the name and
    accepts characters with a base58 form in either case; [Sensitive]
    accepts only base58 characters. [kind] defaults to [Protocol]. A name
    whose first character cannot appear at the name's position is refused
    (for KT1, the 4th character is in [8-9, A-H, J-N, P-X]). *)

val name : t -> string

val case_mode : t -> case_mode

val kind : t -> kind

val matches : t -> string -> bool
(** Exact rule on a full address, from the kind's name position:
    insensitive [lowercase address.[pos..pos+len) = name], sensitive exact. *)

val intervals : t -> (int64 * int64) array
(** Sorted, disjoint intervals of keys; every matching address has its key
    in one of them. *)

val top64 : string -> int64
(** Protocol key of a 32-byte digest:
    [(0x02aa ‖ digest ‖ checksum) >> 240] = [0x02aa << 48 | digest[0..5]]. *)

val key : kind -> string -> int64
(** Key of a digest: [top64] for [Protocol]; for [Contract] (20-byte
    digest), [be64(digest[0..7]) xor 2^63], ordered as unsigned by signed
    comparison. *)

val in_intervals : t -> int64 -> bool

val reachable : kind -> string
(** The characters that can appear at the kind's name position, in
    alphabet order. *)

val expected_rate : t -> float
(** Expected number of candidates per prefilter hit. *)
