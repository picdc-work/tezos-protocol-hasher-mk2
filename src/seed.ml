type t = {text : string; layout : Layout.t}

let make text =
  {
    text;
    layout =
      Layout.make (Bytes.of_string (text ^ "0000000000000000")) ~digits_offset:(String.length text);
  }

let bytes s n = s.text ^ Layout.nonce_text n

let literal s = "\"" ^ String.escaped s ^ "\""

let blocks s = (s.layout.length + 127) / 128
