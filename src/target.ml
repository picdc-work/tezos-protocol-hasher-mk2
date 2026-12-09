type case_mode = Insensitive | Sensitive

type kind = Protocol | Contract

type t = {
  name : string;
  case_mode : case_mode;
  kind : kind;
  intervals : (int64 * int64) array;
}

let name t = t.name

let case_mode t = t.case_mode

let kind t = t.kind

let intervals t = t.intervals

let alphabet = Protocol_hash.alphabet

let alphabet_chars = List.init (String.length alphabet) (String.get alphabet)

let variants case_mode c =
  match case_mode with
  | Sensitive -> if String.contains alphabet c then [c] else []
  | Insensitive -> List.filter (fun a -> Char.lowercase_ascii a = c) alphabet_chars

let valid_set = "1-9, A-H, J-N, P-Z, a-k, m-z"

(* Address kinds (research R4 of feature 002). N is the integer of
   version ‖ payload ‖ checksum; its base58 encoding is the address. *)
type spec = {
  nmin : Z.t;  (** smallest N: version followed by zeros *)
  nmax : Z.t;
  ndigits : int;  (** base58 length of every N *)
  name_position : int;  (** 0-based index of the name's first character *)
  key_of_n : Z.t -> int64;  (** key of the smallest/largest N of an interval *)
  key_space : float;
}

let p58 k = Z.pow (Z.of_int 58) k

let make_spec ~version ~payload_bytes ~name_position ~key_of_n ~key_space =
  let vbits = 8 * String.length version in
  let total_bits = vbits + (8 * (payload_bytes + 4)) in
  let v = Protocol_hash.z_of_be version in
  let nmin = Z.shift_left v (total_bits - vbits) in
  let nmax = Z.pred (Z.shift_left (Z.succ v) (total_bits - vbits)) in
  let ndigits = String.length (Protocol_hash.b58_encode_z nmin) in
  assert (ndigits = String.length (Protocol_hash.b58_encode_z nmax)) ;
  {nmin; nmax; ndigits; name_position; key_of_n = key_of_n ~total_bits ~nmin; key_space}

(* Protocol hash: top64 of N, i.e. 0x02aa ‖ digest[0..5] (feature 001). *)
let protocol_spec =
  lazy
    (make_spec ~version:Protocol_hash.prefix ~payload_bytes:32 ~name_position:2
       ~key_of_n:(fun ~total_bits ~nmin:_ n -> Z.to_int64 (Z.shift_right n (total_bits - 64)))
       ~key_space:(2. ** 48.))

(* KT1: be64(digest[0..7]) xor 2^63 = ((N - N_min) >> 128) - 2^63. *)
let contract_spec =
  lazy
    (make_spec ~version:"\002\090\121" ~payload_bytes:20 ~name_position:3
       ~key_of_n:(fun ~total_bits:_ ~nmin n ->
         (* N - N_min = digest * 2^32 + checksum; its top 64 digest bits *)
         Z.to_int64 (Z.sub (Z.shift_right (Z.sub n nmin) 128) (Z.shift_left Z.one 63)))
       ~key_space:(2. ** 64.))

let spec = function Protocol -> Lazy.force protocol_spec | Contract -> Lazy.force contract_spec

let index c = String.index alphabet c

let base58_digits n len =
  (* the [len] base58 digits of n, most significant first *)
  let a = Array.make len 0 in
  let n = ref n in
  for i = len - 1 downto 0 do
    let q, r = Z.div_rem !n (Z.of_int 58) in
    a.(i) <- Z.to_int r ;
    n := q
  done ;
  a

(* Numeric values of the leading [k] base58 digits that some N can have. *)
let prefixes sp k =
  let unit = p58 (sp.ndigits - k) in
  let lo = Z.div sp.nmin unit and hi = Z.div sp.nmax unit in
  let rec go p acc = if Z.gt p hi then List.rev acc else go (Z.succ p) (p :: acc) in
  go lo []

let reachable kind =
  let sp = spec kind in
  let k = sp.name_position + 1 in
  let chars =
    List.map (fun p -> alphabet.[(base58_digits p k).(k - 1)]) (prefixes sp k)
  in
  String.concat "" (List.map (String.make 1) (List.sort_uniq compare chars))

(* "89ABCDEFGHJKLMNPQRSTUVWX" -> "8-9, A-H, J-N, P-X" *)
let ranges s =
  let n = String.length s in
  let rec go i acc =
    if i >= n then List.rev acc
    else begin
      let j = ref i in
      while !j + 1 < n && Char.code s.[!j + 1] = Char.code s.[!j] + 1 do
        incr j
      done ;
      let r = if !j = i then String.make 1 s.[i] else Printf.sprintf "%c-%c" s.[i] s.[!j] in
      go (!j + 1) (r :: acc)
    end
  in
  String.concat ", " (go 0 [])

let compute_intervals kind case_mode name =
  let sp = spec kind in
  let rec combos = function
    | [] -> [""]
    | c :: rest ->
        let tails = combos rest in
        List.concat_map
          (fun v -> List.map (fun t -> String.make 1 v ^ t) tails)
          (variants case_mode c)
  in
  let names = combos (List.init (String.length name) (String.get name)) in
  let pos = sp.name_position in
  let acc = ref [] in
  List.iter
    (fun p ->
      let base = Z.mul p (p58 (sp.ndigits - pos)) in
      List.iter
        (fun v ->
          let k = pos + String.length v in
          let lo = ref base in
          String.iteri
            (fun i c ->
              lo := Z.add !lo (Z.mul (Z.of_int (index c)) (p58 (sp.ndigits - 1 - pos - i))))
            v ;
          let hi = Z.pred (Z.add !lo (p58 (sp.ndigits - k))) in
          let lo = Z.max !lo sp.nmin and hi = Z.min hi sp.nmax in
          if Z.leq lo hi then acc := (sp.key_of_n lo, sp.key_of_n hi) :: !acc)
        names)
    (prefixes sp pos) ;
  let rec merge = function
    | (a, b) :: (c, d) :: rest when c <= Int64.succ b ->
        merge ((a, Int64.max b d) :: rest)
    | x :: rest -> x :: merge rest
    | [] -> []
  in
  Array.of_list (merge (List.sort compare !acc))

let make ?(case_mode = Insensitive) ?(kind = Protocol) raw =
  let name = match case_mode with Insensitive -> String.lowercase_ascii raw | Sensitive -> raw in
  let len = String.length name in
  if len < 1 || len > 9 then
    Error (Printf.sprintf "target %S: the name must have 1 to 9 characters" raw)
  else
    let bad =
      List.sort_uniq compare
        (List.filter
           (fun c -> variants case_mode c = [])
           (List.init len (String.get name)))
    in
    let bad =
      (* report characters as the user typed them *)
      match case_mode with
      | Sensitive -> bad
      | Insensitive ->
          List.sort_uniq compare
            (List.filter
               (fun c -> List.mem (Char.lowercase_ascii c) bad)
               (List.init len (String.get raw)))
    in
    match bad with
    | [] ->
        let intervals = compute_intervals kind case_mode name in
        let reach = reachable kind in
        if Array.length intervals = 0 then
          if not (List.exists (fun v -> String.contains reach v) (variants case_mode name.[0]))
          then
            Error
              (Printf.sprintf "target %S: the %s is one of %s; '%c' cannot appear there" raw
                 (match kind with
                 | Contract -> "4th character of a KT1 address"
                 | Protocol -> "3rd character of a protocol hash")
                 (ranges reach) raw.[0])
          else
            let sp = spec kind in
            let k = sp.name_position + len + 1 in
            let enc n = String.sub (Protocol_hash.b58_encode_z n) 0 k in
            Error
              (Printf.sprintf "target %S: no address of this kind matches it; they range from %s... to %s..."
                 raw (enc sp.nmin) (enc sp.nmax))
        else Ok {name; case_mode; kind; intervals}
    | _ ->
        let quoted = String.concat ", " (List.map (Printf.sprintf "'%c'") bad) in
        Error
          (Printf.sprintf "target %S: %s %s cannot appear in a base58 hash (valid: %s)" raw
             (if List.length bad = 1 then "character" else "characters")
             quoted valid_set)

let matches t hash =
  let pos = (spec t.kind).name_position in
  let n = String.length t.name in
  String.length hash >= n + pos
  &&
  let s = String.sub hash pos n in
  match t.case_mode with
  | Insensitive -> String.lowercase_ascii s = t.name
  | Sensitive -> s = t.name

let top64 d =
  let b i = Int64.of_int (Char.code d.[i]) in
  let ( |: ) = Int64.logor and ( <<: ) = Int64.shift_left in
  0x02aa000000000000L |: (b 0 <<: 40) |: (b 1 <<: 32) |: (b 2 <<: 24)
  |: (b 3 <<: 16) |: (b 4 <<: 8) |: b 5

let key kind d =
  match kind with
  | Protocol -> top64 d
  | Contract -> Int64.logxor (String.get_int64_be d 0) Int64.min_int

let in_intervals t x =
  let iv = t.intervals in
  let rec go lo hi =
    (* first index with fst > x, in [lo, hi) *)
    if lo >= hi then lo
    else
      let mid = (lo + hi) / 2 in
      if fst iv.(mid) <= x then go (mid + 1) hi else go lo mid
  in
  let i = go 0 (Array.length iv) - 1 in
  i >= 0 && x <= snd iv.(i)

let expected_rate t =
  let width (lo, hi) =
    match t.kind with
    | Protocol -> Int64.to_float (Int64.sub hi lo) +. 1.
    | Contract -> Int64.to_float hi -. Int64.to_float lo +. 1.
  in
  let covered = Array.fold_left (fun acc iv -> acc +. width iv) 0. t.intervals in
  if covered = 0. then infinity else (spec t.kind).key_space /. covered
