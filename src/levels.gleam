//// The five Circuit Game shapes, in order. The first source matches the
//// "circuit game" example, so opening that drawing starts the set.

/// Menu name for the set. An older save may still say "circuit".
pub const name = "circuit game"

pub type Level {
  Level(name: String, source: String)
}

pub fn all() -> List(Level) {
  [
    Level("Lanes", door),
    Level("Hooks", hooks),
    Level("Arches", arches),
    Level("Fork", fork),
    Level("Crown", crown),
  ]
}

pub fn count() -> Int {
  5
}

pub fn get(index: Int) -> Result(Level, Nil) {
  get_at(all(), index)
}

/// The drawing saved as Circuit Game. An exact match starts the set.
pub fn is_opening(source: String) -> Bool {
  source == door
}

/// Replace a saved copy of an older Door, so the set still starts.
pub fn migrate(source: String) -> String {
  case
    source == legacy_door
    || source == staggered_door
    || source == synced_door
  {
    True -> door
    False -> source
  }
}

fn get_at(levels: List(Level), index: Int) -> Result(Level, Nil) {
  case levels {
    [] -> Error(Nil)
    [first, ..rest] ->
      case index {
        0 -> Ok(first)
        _ -> get_at(rest, index - 1)
      }
  }
}

const legacy_door = "fn draw(shape_slider: Int) -> List(Path) {
  [
    Path(Wire(Point(-180, -220), Point(180, -220)), 0, 12, 4),
    Path(Wire(Point(-180, -220), Point(-180, 160)), 12, 24, 4),
    Path(Wire(Point(180, -220), Point(180, 160)), 12, 24, 4),
    Path(Wire(Point(-180, 160), Point(0, 160)), 24, 36, 4),
    Path(Wire(Point(180, 160), Point(0, 160)), 36, 48, 4),
    Path(Bulb(Point(0, 160)), 0, 1, 6),
    Path(Line(Point(-50, 230), Point(50, 230)), 0, 8, 2),
  ]
}
"

const staggered_door = "fn draw(shape_slider: Int) -> List(Path) {
  [
    Path(Wire(Point(-180, -220), Point(180, -220)), 0, 12, 4),
    Path(Wire(Point(-180, -220), Point(-180, 160)), 12, 24, 4),
    Path(Wire(Point(180, -220), Point(180, 160)), 12, 24, 4),
    Path(Wire(Point(-180, 160), Point(0, 160)), 24, 36, 4),
    Path(Wire(Point(180, 160), Point(0, 160)), 36, 48, 4),
    Path(Bulb(Point(0, 160)), 0, 1, 6),
    Path(Line(Point(-50, 230), Point(50, 230)), 20, 64, 2),
  ]
}
"

const synced_door = "fn draw(shape_slider: Int) -> List(Path) {
  [
    Path(Wire(Point(-180, -220), Point(180, -220)), 0, 12, 4),
    Path(Wire(Point(-180, -220), Point(-180, 160)), 12, 26, 4),
    Path(Wire(Point(180, -220), Point(180, 160)), 12, 26, 4),
    Path(Wire(Point(-180, 160), Point(0, 160)), 26, 40, 4),
    Path(Wire(Point(180, 160), Point(0, 160)), 26, 40, 4),
    Path(Bulb(Point(0, 160)), 0, 1, 6),
    Path(Line(Point(-50, 230), Point(50, 230)), 16, 48, 2),
  ]
}
"

const door = "fn draw(shape_slider: Int) -> List(Path) {
  [
    Path(Wire(Point(-170, -220), Point(-32, 150)), 0, 30, 4),
    Path(Wire(Point(0, -220), Point(0, 128)), 0, 30, 4),
    Path(Wire(Point(170, -220), Point(32, 150)), 0, 30, 4),
    Path(Bulb(Point(0, 160)), 0, 1, 6),
    Path(Line(Point(-50, 230), Point(50, 230)), 10, 38, 2),
  ]
}
"

const hooks = "fn draw(shape_slider: Int) -> List(Path) {
  [
    Path(Line(Point(-200, -220), Point(-200, 40)), 0, 30, 3),
    Path(Wire(Point(-200, -220), Point(-30, 152)), 0, 30, 4),
    Path(Wire(Point(0, -220), Point(0, 128)), 0, 30, 4),
    Path(Line(Point(200, -220), Point(200, 40)), 0, 30, 3),
    Path(Wire(Point(200, -220), Point(30, 152)), 0, 30, 4),
    Path(Bulb(Point(0, 160)), 0, 1, 6),
    Path(Line(Point(-46, 220), Point(46, 220)), 10, 38, 2),
  ]
}
"

const arches = "fn draw(shape_slider: Int) -> List(Path) {
  [
    Path(Line(Point(-160, -160), Point(-160, 70)), 0, 30, 3),
    Path(Line(Point(-130, -220), Point(-160, 70)), 0, 30, 3),
    Path(Wire(Point(-130, -220), Point(-26, 150)), 0, 30, 4),
    Path(Wire(Point(0, -255), Point(0, 126)), 0, 30, 4),
    Path(Line(Point(160, -160), Point(160, 70)), 0, 30, 3),
    Path(Line(Point(130, -220), Point(160, 70)), 0, 30, 3),
    Path(Wire(Point(130, -220), Point(26, 150)), 0, 30, 4),
    Path(Bulb(Point(0, 160)), 0, 1, 6),
    Path(Line(Point(-40, 220), Point(40, 220)), 10, 38, 2),
  ]
}
"

const fork = "fn draw(shape_slider: Int) -> List(Path) {
  [
    Path(Wire(Point(-160, -220), Point(0, 134)), 0, 30, 4),
    Path(Wire(Point(160, -220), Point(0, 134)), 0, 30, 4),
    Path(Bulb(Point(0, 160)), 0, 1, 6),
    Path(Line(Point(-46, 220), Point(46, 220)), 10, 38, 2),
  ]
}
"

const crown = "fn draw(shape_slider: Int) -> List(Path) {
  [
    Path(Wire(Point(-170, -230), Point(0, 132)), 0, 30, 4),
    Path(Wire(Point(0, -270), Point(0, 132)), 0, 30, 4),
    Path(Wire(Point(170, -230), Point(0, 132)), 0, 30, 4),
    Path(Bulb(Point(0, 160)), 0, 1, 6),
    Path(Line(Point(-50, 230), Point(50, 230)), 10, 38, 2),
  ]
}
"
