//// The library of saved drawings. A drawing is a name and the source of its draw
//// function.

import gleam/int
import gleam/list
import gleam/result
import gleam/string

// One localStorage entry holds every drawing and which one is open. Each name
// and source is stored as itself, after a grapheme-length line, so the code the
// user typed appears unchanged in the stored text.
const library_key = "drawings"

const best_key = "circuit-best"

/// The saved library: every drawing, and the name of the one that was open.
pub fn load() -> Result(#(List(#(String, String)), String), Nil) {
  use stored <- result.try(storage_get(library_key))
  decode(stored)
}

/// Replace the saved library. `drawings` is name/source pairs; `selected` is the
/// drawing that should be open after a reload.
pub fn save(drawings: List(#(String, String)), selected: String) -> Nil {
  storage_set(library_key, encode(drawings, selected))
}

/// The best score from a finished Circuit Game, or 0 if none is saved.
pub fn load_best() -> Int {
  case storage_get(best_key) {
    Ok(text) ->
      case int.parse(text) {
        Ok(score) -> int.max(0, score)
        Error(_) -> 0
      }
    Error(_) -> 0
  }
}

/// Remember the best score from a finished Circuit Game.
pub fn save_best(score: Int) -> Nil {
  storage_set(best_key, int.to_string(score))
}

fn encode(drawings: List(#(String, String)), selected: String) -> String {
  let header =
    chunk(selected) <> int.to_string(list.length(drawings)) <> "\n"
  list.fold(drawings, header, fn(acc, drawing) {
    let #(name, source) = drawing
    acc <> chunk(name) <> chunk(source)
  })
}

// `<grapheme count>\n<text>`, with the text not escaped.
fn chunk(text: String) -> String {
  int.to_string(string.length(text)) <> "\n" <> text
}

fn decode(
  stored: String,
) -> Result(#(List(#(String, String)), String), Nil) {
  use #(selected, rest) <- result.try(take_chunk(stored))
  use #(count_text, rest) <- result.try(string.split_once(rest, "\n"))
  use count <- result.try(int.parse(count_text))
  case count <= 0 {
    True -> Error(Nil)
    False -> {
      use #(drawings, rest) <- result.try(take_drawings(count, rest, []))
      case rest == "" {
        True -> Ok(#(list.reverse(drawings), selected))
        False -> Error(Nil)
      }
    }
  }
}

fn take_drawings(
  count: Int,
  rest: String,
  acc: List(#(String, String)),
) -> Result(#(List(#(String, String)), String), Nil) {
  case count {
    0 -> Ok(#(acc, rest))
    _ -> {
      use #(name, rest) <- result.try(take_chunk(rest))
      use #(source, rest) <- result.try(take_chunk(rest))
      take_drawings(count - 1, rest, [#(name, source), ..acc])
    }
  }
}

fn take_chunk(rest: String) -> Result(#(String, String), Nil) {
  use #(len_text, after) <- result.try(string.split_once(rest, "\n"))
  use len <- result.try(int.parse(len_text))
  case len < 0 {
    True -> Error(Nil)
    False -> {
      let text = string.slice(after, 0, len)
      case string.length(text) == len {
        // Slice by graphemes. drop_start counts UTF-8 bytes, which does not
        // line up with JavaScript strings, so non-English text would not
        // round-trip.
        True -> {
          let remaining =
            string.slice(after, len, string.length(after) - len)
          Ok(#(text, remaining))
        }
        False -> Error(Nil)
      }
    }
  }
}

// ── localStorage (data_ffi.mjs) ───────────────────────────────────────────────

/// The string stored in localStorage under key, or an Error if there isn't one.
@external(javascript, "./data_ffi.mjs", "storageGet")
pub fn storage_get(key: String) -> Result(String, Nil)

/// Store value in localStorage under key, replacing anything already there. If that
/// isn't possible, this logs the reason to the browser console.
@external(javascript, "./data_ffi.mjs", "storageSet")
pub fn storage_set(key: String, value: String) -> Nil

// ── The new-drawing prompt (data_ffi.mjs) ─────────────────────────────────────

/// Prompt the user to name a new drawing; "" (empty string) means they
/// cancelled or left it blank.
@external(javascript, "./data_ffi.mjs", "promptDrawingName")
pub fn prompt_drawing_name() -> String
