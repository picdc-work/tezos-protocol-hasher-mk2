(** KT1 addresses of contracts the protocol originates from
    [Operation_hash.hash_string [seed]] (research R1 of feature 002):
    [b58check(\002\090\121 ‖ Blake2b-160(Blake2b-256(seed) ‖ int32_be index))]. *)

val contract_prefix : string
(** ["\002\090\121"]: addresses start with [KT1] and have 36 characters. *)

val operation_prefix : string
(** ["\005\116"]: operation hashes start with [o] and have 51 characters. *)

val b58check : prefix:string -> string -> string
(** Base58check of [prefix ‖ payload] with the double SHA-256 checksum. *)

val index_bytes : int -> string
(** The index as 4 big-endian bytes. *)

val valid_index : int -> bool
(** [0 <= i <= 2147483647]: the protocol's index is a non-negative int32. *)

val contract_digest : seed:string -> index:int -> string
(** The 20-byte contract hash, with this repository's {!Blake2b}. *)

val address : seed:string -> index:int -> string

val operation_hash : string -> string
(** Base58 operation hash of [Operation_hash.hash_string [seed]]. *)

val address_reference : seed:string -> index:int -> string
(** Same as {!address}, computed with digestif and a separate base58
    encoder, independently of {!Blake2b} and {!Protocol_hash}. *)

val operation_hash_reference : string -> string
