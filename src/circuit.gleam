//// Circuit Break: power spreads through finished wires, and a click cuts one.

import gleam/float
import gleam/int
import gleam/list
import gleam/result
import gleam/string
import render
import shape.{type Path, type Point, Bulb, Line, Point, Wire}

const line_color = "#d4c5a0"

const wire_color = "#6a8cff"

const live_color = "#7dffb3"

const cut_color = "#6a5348"

const bulb_color = "#8a8aa0"

const lit_color = "#ffe56a"

const source_color = "#ffcc66"

// Endpoints at least this close belong to the same joint.
const join = 12.0

// A bulb this close to a live wire lights up.
const bulb_reach = 36.0

// A click this close to a wire cuts it.
const cut_reach = 24.0

// Far past the end of any round. A cut stays cut, so the wire cannot turn
// green again after the player has already stopped it.
const cut_until = 1000000.0

pub type Outcome {
  None
  Ongoing
  Won
  Lost
}

pub type Frame {
  Frame(
    paths: List(render.RenderPath),
    message: String,
    key: String,
    outcome: Outcome,
    // The wire the power is stuck on, or -1 while it can still move.
    parked: Int,
  )
}

type Seg {
  Seg(index: Int, a: Point, b: Point, from_source: Bool)
}

/// Where power enters. The shape slider slides it across the top of the canvas.
pub fn source_at(slider: Int) -> Point {
  Point(int.to_float(slider - 50) *. 8.0, -300.0)
}

/// The paths to draw right now, plus the win/lose line.
pub type Chop {
  Missed
  // The gold ring is feeding this wire, so it cannot be cut.
  Blocked
  Slashed(cuts: List(#(Int, Float)))
}

pub fn present(
  paths: List(Path),
  cuts: List(#(Int, Float)),
  slider: Int,
  clock: Float,
  parked: Int,
) -> Frame {
  let aim = source_at(slider)
  let snapped = snap(paths, aim)
  let cuts = fresh(cuts, clock)
  // On a lone wire, sitting on a cut sticks the ring there and the power stays
  // off. Joined wires share power, so the ring can still move and the other
  // wires stay on until they are cut too.
  let held = case parked >= 0 && !linked(paths, parked) {
    True -> parked
    False ->
      case snapped {
        Ok(#(index, _)) ->
          case list.contains(cuts, index) && !linked(paths, index) {
            True -> index
            False -> -1
          }
        Error(_) -> -1
      }
  }
  let ring = case held >= 0 {
    True ->
      case point_on(paths, held, aim) {
        Ok(at) -> at
        Error(_) -> aim
      }
    False ->
      case snapped {
        Ok(#(_, at)) -> at
        Error(_) -> aim
      }
  }
  let fed = case held >= 0 {
    True -> Error(Nil)
    False ->
      case snapped {
        Ok(#(index, _)) -> Ok(index)
        Error(_) -> Error(Nil)
      }
  }
  let live = live_wires(paths, cuts, fed, clock)
  let lit = bulb_lit(paths, live)
  let #(message, outcome) = judge(paths, live, lit, clock, fed, cuts, held)
  let colors = list.index_map(paths, fn(path, i) { color_of(path, i, cuts, live, lit) })
  let drawn =
    list.zip(paths, colors)
    |> list.map(fn(pair) { render.render_path(pair.0, pair.1) })
  let drawn = case has_circuit(paths) {
    True -> list.append(drawn, [source_mark(ring)])
    False -> drawn
  }
  let key =
    message
    <> "|"
    <> string.join(colors, ",")
    <> "|"
    <> float.to_string(ring.x)
    <> ","
    <> float.to_string(ring.y)
  Frame(drawn, message, key, outcome, held)
}

/// True when this drawing is a circuit the game can play.
pub fn is_circuit(paths: List(Path)) -> Bool {
  has_circuit(paths)
}

/// Cut the wire under the click. The wire the ring is sitting on cannot be cut.
/// The cut stays for the rest of the round.
pub fn cut(
  paths: List(Path),
  cuts: List(#(Int, Float)),
  at: Point,
  slider: Int,
  clock: Float,
  parked: Int,
) -> Chop {
  let on_ring = case parked >= 0 && !linked(paths, parked) {
    True -> parked
    False ->
      case snap(paths, source_at(slider)) {
        Ok(#(index, _)) -> index
        Error(_) -> -1
      }
  }
  case nearest_wire(paths, at, clock) {
    Error(Nil) -> Missed
    Ok(index) ->
      case index == on_ring {
        True -> Blocked
        False -> Slashed(renew(cuts, index, cut_until))
      }
  }
}

fn fresh(cuts: List(#(Int, Float)), clock: Float) -> List(Int) {
  list.filter_map(cuts, fn(cut) {
    let #(index, until) = cut
    case clock <. until {
      True -> Ok(index)
      False -> Error(Nil)
    }
  })
}

fn renew(
  cuts: List(#(Int, Float)),
  index: Int,
  until: Float,
) -> List(#(Int, Float)) {
  [#(index, until), ..list.filter(cuts, fn(cut) { cut.0 != index })]
}

// The ring always sits on the nearest wire. Power enters that wire only.
fn snap(paths: List(Path), aim: Point) -> Result(#(Int, Point), Nil) {
  let found =
    list.index_fold(paths, Error(Nil), fn(best, path, index) {
      case path.shape {
        Wire(a, b) -> {
          let at = closest_point(aim, a, b)
          closer_snap(best, index, at, dist(aim, at))
        }
        _ -> best
      }
    })
  case found {
    Error(Nil) -> Error(Nil)
    Ok(#(index, at, _)) -> Ok(#(index, at))
  }
}

fn closer_snap(
  best: Result(#(Int, Point, Float), Nil),
  index: Int,
  at: Point,
  distance: Float,
) -> Result(#(Int, Point, Float), Nil) {
  case best {
    Error(Nil) -> Ok(#(index, at, distance))
    Ok(#(_, _, previous)) ->
      case distance <. previous {
        True -> Ok(#(index, at, distance))
        False -> best
      }
  }
}

fn color_of(
  path: Path,
  index: Int,
  cuts: List(Int),
  live: List(Seg),
  lit: Bool,
) -> String {
  case path.shape {
    Line(_, _) -> line_color
    Wire(_, _) ->
      case list.contains(cuts, index) {
        True -> cut_color
        False ->
          case list.any(live, fn(seg) { seg.index == index }) {
            True -> live_color
            False -> wire_color
          }
      }
    Bulb(_) ->
      case lit {
        True -> lit_color
        False -> bulb_color
      }
  }
}

fn point_on(paths: List(Path), index: Int, aim: Point) -> Result(Point, Nil) {
  case list_at(paths, index) {
    Ok(path) ->
      case path.shape {
        Wire(a, b) -> Ok(closest_point(aim, a, b))
        _ -> Error(Nil)
      }
    Error(_) -> Error(Nil)
  }
}

fn list_at(paths: List(Path), index: Int) -> Result(Path, Nil) {
  case paths {
    [] -> Error(Nil)
    [path, ..rest] ->
      case index {
        0 -> Ok(path)
        _ -> list_at(rest, index - 1)
      }
  }
}

fn judge(
  paths: List(Path),
  live: List(Seg),
  lit: Bool,
  clock: Float,
  fed: Result(Int, Nil),
  cuts: List(Int),
  held: Int,
) -> #(String, Outcome) {
  case has_circuit(paths) {
    False -> #("", None)
    True ->
      case lit {
        True -> #("Power reached the bulb", Lost)
        False ->
          case has_bulb(paths) && clock >=. finished_at(paths) {
            True -> #("The bulb stayed dark", Won)
            False ->
              case live {
                [] -> #(idle_line(fed, cuts, held), Ongoing)
                _ -> #(
                  case linked_circuit(paths) {
                    True ->
                      "The ring blocks the wire it sits on. Slide it, then cut every wire that reaches the bulb."
                    False ->
                      "Green wires have power. Cut a different wire, then move the power onto that cut."
                  },
                  Ongoing,
                )
              }
          }
      }
  }
}

fn idle_line(fed: Result(Int, Nil), cuts: List(Int), held: Int) -> String {
  case held >= 0 {
    True -> "The power is on a cut wire. It stays off."
    False ->
      case fed {
        Ok(index) ->
          case list.contains(cuts, index) {
            True -> "The power is on a cut wire. It stays off."
            False -> "That wire is still being drawn."
          }
        Error(_) -> "Move the shape slider onto a wire."
      }
  }
}

fn has_circuit(paths: List(Path)) -> Bool {
  list.any(paths, fn(path) {
    case path.shape {
      Wire(_, _) | Bulb(_) -> True
      Line(_, _) -> False
    }
  })
}

fn has_bulb(paths: List(Path)) -> Bool {
  list.any(paths, fn(path) {
    case path.shape {
      Bulb(_) -> True
      _ -> False
    }
  })
}

fn finished_at(paths: List(Path)) -> Float {
  list.fold(paths, 0.0, fn(end, path) { float.max(end, finish(path)) })
}

fn finish(path: Path) -> Float {
  case path.end >. path.start {
    True -> path.end
    False -> path.start
  }
}

fn drawn(path: Path, clock: Float) -> Bool {
  clock >=. path.start && clock >=. finish(path)
}

// Joined wires count as one circuit, including wires that are already cut, so
// the last uncut path still carries power.
fn linked(paths: List(Path), index: Int) -> Bool {
  list.length(grow_ids(wire_ends(paths), [index])) >= 2
}

fn linked_circuit(paths: List(Path)) -> Bool {
  list.any(wire_ends(paths), fn(wire) { linked(paths, wire.0) })
}

fn wire_ends(paths: List(Path)) -> List(#(Int, Point, Point)) {
  list.index_map(paths, fn(path, index) { #(index, path) })
  |> list.filter_map(fn(item) {
    let #(index, path) = item
    case path.shape {
      Wire(a, b) -> Ok(#(index, a, b))
      _ -> Error(Nil)
    }
  })
}

fn grow_ids(
  wires: List(#(Int, Point, Point)),
  seen: List(Int),
) -> List(Int) {
  let more =
    list.filter_map(wires, fn(wire) {
      let #(index, _, _) = wire
      let touches =
        list.any(seen, fn(at) {
          case list.find(wires, fn(other) { other.0 == at }) {
            Ok(other) -> index != at && joined_ends(wire, other)
            Error(_) -> False
          }
        })
      case touches && !list.contains(seen, index) {
        True -> Ok(index)
        False -> Error(Nil)
      }
    })
  case more {
    [] -> seen
    _ -> grow_ids(wires, list.append(seen, more))
  }
}

fn joined_ends(
  one: #(Int, Point, Point),
  other: #(Int, Point, Point),
) -> Bool {
  let #(_, a1, b1) = one
  let #(_, a2, b2) = other
  near(a1, a2)
  || near(a1, b2)
  || near(b1, a2)
  || near(b1, b2)
  || crosses(a1, b1, a2, b2)
}

// A crossing counts. Touching only at an endpoint is handled above.
fn crosses(a: Point, b: Point, c: Point, d: Point) -> Bool {
  let o1 = orient(a, b, c)
  let o2 = orient(a, b, d)
  let o3 = orient(c, d, a)
  let o4 = orient(c, d, b)
  o1 *. o2 <. 0.0 && o3 *. o4 <. 0.0
}

fn orient(p: Point, q: Point, r: Point) -> Float {
  { q.x -. p.x } *. { r.y -. p.y } -. { q.y -. p.y } *. { r.x -. p.x }
}

fn live_wires(
  paths: List(Path),
  cuts: List(Int),
  fed: Result(Int, Nil),
  clock: Float,
) -> List(Seg) {
  let wires =
    list.index_map(paths, fn(path, i) { #(i, path) })
    |> list.filter_map(fn(item) {
      let #(i, path) = item
      case path.shape {
        Wire(a, b) ->
          case drawn(path, clock) && !list.contains(cuts, i) {
            True -> {
              let from_ring = case fed {
                Ok(index) -> index == i
                Error(_) -> False
              }
              // A wire joined to another one keeps power even after the ring
              // moves, so every path to the bulb has to be cut.
              Ok(Seg(i, a, b, from_ring || linked(paths, i)))
            }
            False -> Error(Nil)
          }
        _ -> Error(Nil)
      }
    })
  grow(wires, list.filter(wires, fn(seg) { seg.from_source }))
}

fn grow(wires: List(Seg), powered: List(Seg)) -> List(Seg) {
  let more =
    list.filter(wires, fn(wire) {
      list.any(powered, fn(live) { live.index == wire.index || joins(live, wire) })
    })
  case list.length(more) == list.length(powered) {
    True -> powered
    False -> grow(wires, more)
  }
}

fn joins(one: Seg, other: Seg) -> Bool {
  near(one.a, other.a)
  || near(one.a, other.b)
  || near(one.b, other.a)
  || near(one.b, other.b)
}

fn bulb_lit(paths: List(Path), live: List(Seg)) -> Bool {
  list.any(paths, fn(path) {
    case path.shape {
      Bulb(center) ->
        list.any(live, fn(seg) {
          dist_to_segment(center, seg.a, seg.b) <=. bulb_reach
        })
      _ -> False
    }
  })
}

fn nearest_wire(paths: List(Path), at: Point, clock: Float) -> Result(Int, Nil) {
  let found =
    list.index_fold(paths, Error(Nil), fn(best, path, index) {
      case path.shape {
        // A wire that has not started drawing yet is not there to cut.
        Wire(a, b) if clock >=. path.start -> {
          let distance = dist_to_segment(at, a, b)
          case distance <=. cut_reach {
            True -> closer(best, index, distance)
            False -> best
          }
        }
        _ -> best
      }
    })
  case found {
    Error(Nil) -> Error(Nil)
    Ok(#(index, _)) -> Ok(index)
  }
}

fn closer(best: Result(#(Int, Float), Nil), index: Int, distance: Float) -> Result(#(Int, Float), Nil) {
  case best {
    Error(Nil) -> Ok(#(index, distance))
    Ok(#(_, previous)) ->
      case distance <. previous {
        True -> Ok(#(index, distance))
        False -> best
      }
  }
}

fn source_mark(source: Point) -> render.RenderPath {
  render.RenderPath(
    points: render.loop_points(source, 16.0),
    thickness: 3.0,
    color: source_color,
    start: 0.0,
    end: 0.0,
  )
}

fn near(a: Point, b: Point) -> Bool {
  dist(a, b) <=. join
}

fn dist(a: Point, b: Point) -> Float {
  let dx = a.x -. b.x
  let dy = a.y -. b.y
  result.unwrap(float.square_root(dx *. dx +. dy *. dy), 0.0)
}

fn closest_point(p: Point, a: Point, b: Point) -> Point {
  let abx = b.x -. a.x
  let aby = b.y -. a.y
  let len2 = abx *. abx +. aby *. aby
  case len2 <=. 0.0 {
    True -> a
    False -> {
      let along = { p.x -. a.x } *. abx +. { p.y -. a.y } *. aby
      let t = float.clamp(along /. len2, min: 0.0, max: 1.0)
      Point(a.x +. abx *. t, a.y +. aby *. t)
    }
  }
}

fn dist_to_segment(p: Point, a: Point, b: Point) -> Float {
  dist(p, closest_point(p, a, b))
}

