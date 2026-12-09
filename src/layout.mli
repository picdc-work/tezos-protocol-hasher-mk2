(** A message whose Blake2b-256 digest is searched: bytes with 16 decimal
    digits at a fixed offset (research R2 of feature 002). A protocol dump
    has 4 bytes after the digits; a KT1 seed has none. *)

type layout_case =
  | A  (** all 16 digits in the final Blake2b block ([F >= 16 + suffix]) *)
  | B  (** some launch/thread digits in the next-to-last block *)
  | C  (** loop digits in the next-to-last block ([F < 2 + suffix]) *)

type t = private {
  data : Bytes.t;  (** whole message, digits as given *)
  length : int;  (** L *)
  digits_offset : int;  (** d *)
  suffix : int;  (** [L - d - 16] *)
  final_block_length : int;  (** F = ((L - 1) mod 128) + 1 *)
  final_block_offset : int;  (** L - F *)
  layout_case : layout_case;
  base_offset : int;
      (** first block containing a digit: [final_block_offset] in case A,
          [final_block_offset - 128] otherwise *)
  base_state : int64 array;
      (** Blake2b-256 chaining value after every block before [base_offset] *)
}

val make : Bytes.t -> digits_offset:int -> t
(** The bytes are copied. Raises [Invalid_argument "Layout.make:
    digits_offset"] unless [0 <= digits_offset <= L - 16]. *)

val case_name : layout_case -> string

val thread_digits_in_final_block : t -> bool
(** The 6 thread digits (offsets [d+8 .. d+13]) are all in the final block. *)

val nonce_text : int64 -> string
(** Exactly 16 decimal digits, zero-padded. *)

val with_nonce : t -> int64 -> Bytes.t
(** The whole message with the digits replaced by the nonce. *)

val blocks_with_nonce : t -> int64 -> int64 array list
(** The block(s) from [base_offset] to the end (1 in case A, 2 otherwise),
    with the nonce written in. *)

val digest : t -> int64 -> string
(** Blake2b-256 of the message with that nonce, from [base_state]. *)

val digest_full : t -> int64 -> string
(** Same, computed by digestif over the whole message (independent path). *)
