type layout_case = Layout.layout_case = A | B | C

type t = {
  path : string;
  data : Bytes.t;
  length : int;
  digits_offset : int;
  final_block_length : int;
  final_block_offset : int;
  layout_case : layout_case;
  base_offset : int;
  base_state : int64 array;
  layout : Layout.t;
}

let marker = "(* Vanity nonce: "

let tail = " *)\n"

let line_length = String.length marker + 16 + String.length tail

let case_name = Layout.case_name

let read path =
  match open_in_bin path with
  | exception Sys_error e -> Error e
  | ic ->
      Fun.protect
        ~finally:(fun () -> close_in_noerr ic)
        (fun () ->
          match really_input_string ic (in_channel_length ic) with
          | s -> Ok (Bytes.unsafe_of_string s)
          | exception (Sys_error e | Failure e) -> Error (path ^ ": " ^ e))

(* The last line of the file, at most 60 characters (with "..." before). *)
let found data len =
  let n = min len 200 in
  let s = Bytes.sub_string data (len - n) n in
  let s =
    match String.rindex_from_opt s (max (-1) (String.length s - 2)) '\n' with
    | Some i -> String.sub s (i + 1) (String.length s - i - 1)
    | None -> s
  in
  let k = String.length s in
  if k > 60 then "..." ^ String.sub s (k - 60) 60 else s

let is_digit c = c >= '0' && c <= '9'

let validate path data =
  let len = Bytes.length data in
  let ok =
    len >= line_length
    && Bytes.sub_string data (len - 4) 4 = tail
    && Bytes.sub_string data (len - line_length) (String.length marker) = marker
    && Bytes.for_all is_digit (Bytes.sub data (len - 20) 16)
  in
  if ok then Ok ()
  else
    Error
      (Printf.sprintf
         "%s: expected the dump to end with \"(* Vanity nonce: <16 digits> \
          *)\\n\" (found %S); set the nonce to 0000000000000000 before dumping"
         path (found data len))

let load path =
  match read path with
  | Error e -> Error e
  | Ok data -> (
      match validate path data with
      | Error e -> Error e
      | Ok () ->
          let l = Layout.make data ~digits_offset:(Bytes.length data - 20) in
          Ok
            {
              path;
              data = l.data;
              length = l.length;
              digits_offset = l.digits_offset;
              final_block_length = l.final_block_length;
              final_block_offset = l.final_block_offset;
              layout_case = l.layout_case;
              base_offset = l.base_offset;
              base_state = l.base_state;
              layout = l;
            })

let with_nonce d n = Layout.with_nonce d.layout n

let blocks_with_nonce d n = Layout.blocks_with_nonce d.layout n

let digest d n = Layout.digest d.layout n

let digest_full d n = Layout.digest_full d.layout n
