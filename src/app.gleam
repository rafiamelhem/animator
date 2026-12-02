//// Animator -- an application for program-generated drawings.

import builtins
import circuit
import data
import drawing
import editor
import errors
import examples
import gleam/dynamic/decode
import gleam/float
import gleam/int
import gleam/list
import gleam/result
import gleam/string
import levels
import shape.{type Path, Point}
import lustre
import lustre/attribute as attr
import lustre/effect.{type Effect}
import lustre/element.{type Element}
import lustre/element/html
import lustre/event
import parser
import render

/// Your app's public address, once you've deployed it in Problem 13, such as
/// "https://your-username.github.io/animator/".
pub const public_url = "https://rafiamelhem.github.io/animator/"

/// Set to True if you would like your app's URL included in the course gallery.
pub const include_app_in_gallery = False

/// A link to your video from Problem 14, which anyone with the link can watch.
pub const video_url = "https://drive.google.com/file/d/1kYSGLyC5ipVDCZj6ZQTJWSSQBg_KJrOG/view?usp=sharing"

/// Set to True if you would like your video included in the course gallery.
pub const include_video_in_gallery = False

const default_code = "fn draw(shape_slider: Int) -> List(Path) {\n  [Path(Line(Point(0, 0), Point(100, 100)), 0, 10, 2)]\n}\n"

// The "new drawing" option. Gradescope treats every other option as a drawing,
// and skips only an option whose value is the empty string.
const new_drawing = ""

// Slowest forward speed in Circuit Game. Zero would pause, and below zero rewinds.
const slowest = 0.1

// ── Model ──────────────────────────────────────────────────────────────────────

pub type Model {
  Model(
    // The code in the editor.
    source: String,
    // Whether the code editor is shown.
    code_open: Bool,
    // The shape_slider argument passed to draw, in [0, 100].
    shape_slider: Int,
    // Playback rate: 1.0 is normal, 0 pauses, negative plays backward.
    speed: Float,
    // Named drawings. Starts as examples.all; new ones are appended.
    drawings: List(#(String, String)),
    // Name of the drawing open in the editor.
    selected: String,
    // Parse/eval error message, or "" when the latest run succeeded.
    output: String,
    // The paths from the latest successful draw, and which wires are cut.
    paths: List(Path),
    cuts: List(#(Int, Float)),
    // Wire the power is stuck on after a cut, or -1 while it can still move.
    parked: Int,
    // A short note after a click, such as why a wire could not be cut.
    hint: String,
    hint_at: Float,
    // Circuit Break status, or "" when this drawing is not a circuit.
    status: String,
    // Skips redrawing the canvas when the circuit picture has not changed.
    circuit_key: String,
    // Off for ordinary drawings. A circuit waits on Start, then plays to a result.
    play: Play,
    // The built-in circuit drawing is a five-shape set. A hand-written circuit is not.
    campaign: Bool,
    level: Int,
    streak: Int,
    // A win raises the streak only on the first try at this shape.
    first_try: Bool,
    points: Int,
    // Points added by the latest win, so Retry can take the same amount back.
    last_gain: Int,
    // Best score of a finished game, loaded from this browser.
    best: Int,
    // Set when a finished game scores higher than the saved best.
    banner: String,
    misses: Int,
  )
}

pub type Play {
  Off
  Ready
  Playing
  Won
  Lost
  // Every shape in the set stayed dark.
  Cleared
  // The set ended with at least one miss.
  Finished
}

pub type Msg {
  SetCode(String)
  SetShapeSlider(Int)
  SetSpeed(Float)
  // A name from the menu, or new_drawing to prompt for one.
  SelectDrawing(String)
  // A name the user just typed. "" means they cancelled.
  CreateDrawing(String)
  // The animation clock, in tenths of a second.
  Tick(Float)
  // A click on the canvas, in pixels, plus the canvas size.
  CanvasClick(x: Float, y: Float, width: Float, height: Float)
  // Circuit Break stays on the ready screen until Start, and Restart returns there.
  Start
  Restart
  // Campaign: the next shape, a new run, or the same shapes at another speed.
  Next
  Again
  Faster
  Slower

  // Layout controls
  ToggleCode
}

// ── Init ───────────────────────────────────────────────────────────────────────

pub fn init(_flags: Nil) -> #(Model, Effect(Msg)) {
  let #(drawings, name, source) = restored_library()
  #(
    Model(
      source: source,
      code_open: True,
      shape_slider: 10,
      speed: 1.0,
      drawings: drawings,
      selected: name,
      output: "",
      paths: [],
      cuts: [],
      parked: -1,
      hint: "",
      hint_at: 0.0,
      status: "",
      circuit_key: "",
      play: Off,
      campaign: False,
      level: 0,
      streak: 0,
      first_try: True,
      points: 0,
      last_gain: 0,
      best: data.load_best(),
      banner: "",
      misses: 0,
    ),
    // Effects that happen automatically at the start go here.
    effect.batch([
      open_editor(source),
      effect.from(fn(dispatch) {
        render.watch_clock(fn(t) { dispatch(Tick(t)) })
      }),
    ]),
  )
}

// The library from localStorage, or the examples when nothing is saved.
// The third value is the source of the drawing that should be open.
fn restored_library() -> #(List(#(String, String)), String, String) {
  case data.load() {
    Ok(#(drawings, selected)) -> {
      let had_old_name =
        selected == "circuit" || list.key_find(drawings, "circuit") != Error(Nil)
      let #(named, selected) = adopt_game_name(drawings, selected)
      let migrated = migrate_game(named)
      let #(kept, dropped) = drop_named(migrated, ["fun", "sth"])
      let drawings = add_missing_examples(kept)
      let #(drawings, selected, source) = case list.key_find(drawings, selected) {
        Ok(source) -> #(drawings, selected, source)
        Error(_) -> first_drawing(drawings)
      }
      case had_old_name || migrated != named || dropped || drawings != migrated {
        True -> data.save(drawings, selected)
        False -> Nil
      }
      #(drawings, selected, source)
    }
    Error(_) -> first_drawing(examples.all)
  }
}

// A saved Door from before cuts faded is swapped for the current one.
fn migrate_game(
  drawings: List(#(String, String)),
) -> List(#(String, String)) {
  list.map(drawings, fn(drawing) {
    let #(name, source) = drawing
    case name == levels.name {
      True -> #(name, levels.migrate(source))
      False -> #(name, source)
    }
  })
}

// Older saves called the game "circuit". Keep that drawing, under the new name.
fn adopt_game_name(
  drawings: List(#(String, String)),
  selected: String,
) -> #(List(#(String, String)), String) {
  let has_game = list.key_find(drawings, levels.name) != Error(Nil)
  let drawings =
    list.filter_map(drawings, fn(drawing) {
      let #(name, source) = drawing
      case name == "circuit" {
        True ->
          case has_game {
            True -> Error(Nil)
            False -> Ok(#(levels.name, source))
          }
        False -> Ok(#(name, source))
      }
    })
  let selected = case selected == "circuit" {
    True -> levels.name
    False -> selected
  }
  #(drawings, selected)
}

// Drop drawings the user made by accident and asked to remove.
fn drop_named(
  drawings: List(#(String, String)),
  names: List(String),
) -> #(List(#(String, String)), Bool) {
  let kept =
    list.filter(drawings, fn(drawing) {
      let #(name, _) = drawing
      !list.contains(names, name)
    })
  #(kept, list.length(kept) != list.length(drawings))
}

// Keep saved edits, and append any example that this browser has never stored.
fn add_missing_examples(
  drawings: List(#(String, String)),
) -> List(#(String, String)) {
  list.fold(examples.all, drawings, fn(acc, example) {
    let #(name, _) = example
    case list.key_find(acc, name) {
      Ok(_) -> acc
      Error(_) -> list.append(acc, [example])
    }
  })
}

fn first_drawing(
  drawings: List(#(String, String)),
) -> #(List(#(String, String)), String, String) {
  case drawings {
    [#(name, source), ..] -> #(drawings, name, source)
    [] -> #([#("drawing", default_code)], "drawing", default_code)
  }
}

// Parse and evaluate a draw function at the given shape-slider value, returning
// the rendered paths on success, or a human-readable message on failure.
fn run_source(shape_slider: Int, source: String) -> Result(List(Path), String) {
  case parser.parse_program(source, builtins.global_frame()) {
    Error(msg) -> Error(msg)
    Ok(program) ->
      drawing.try_draw(shape_slider, program)
      // Convert Error(EvalError) to Error(String) with a useful error message.
      |> result.map_error(errors.error_message)
  }
}

// ── Update ─────────────────────────────────────────────────────────────────────

pub fn update(model: Model, msg: Msg) -> #(Model, Effect(Msg)) {
  case msg {
    ToggleCode -> #(Model(..model, code_open: !model.code_open), effect.none())

    // After each keystroke in the editor, evaluate user code and animate it.
    SetCode(text) -> {
      let model =
        Model(
          ..model,
          source: text,
          drawings: save_source(model.drawings, model.selected, text),
        )
      data.save(model.drawings, model.selected)
      show_drawing(model, True)
    }

    SelectDrawing(name) ->
      case name == new_drawing {
        True -> #(
          model,
          effect.from(fn(dispatch) {
            dispatch(CreateDrawing(string.trim(data.prompt_drawing_name())))
          }),
        )
        False -> open_named(model, name)
      }

    // Cancelled prompt: leave the current drawing selected.
    CreateDrawing("") -> #(model, effect.none())
    CreateDrawing(name) -> {
      let drawings = case list.key_find(model.drawings, name) {
        Ok(_) -> model.drawings
        Error(_) -> list.append(model.drawings, [#(name, default_code)])
      }
      open_named(Model(..model, drawings: drawings), name)
    }

    // Shape slider: re-run draw. Keep the clock so a finished drawing updates
    // in place instead of restarting.
    SetShapeSlider(value) -> {
      let model = Model(..model, shape_slider: value)
      show_drawing(model, False)
    }

    SetSpeed(rate) -> {
      // Circuit Game never plays backward. Other drawings still can.
      let rate = case model.campaign {
        True -> float.max(slowest, rate)
        False -> rate
      }
      #(
        Model(..model, speed: rate),
        effect.from(fn(_) { render.set_speed(rate) }),
      )
    }

    Tick(clock) -> paint_frame(model, clock)

    Start ->
      case model.play {
        Ready -> #(
          Model(..model, play: Playing, status: "", circuit_key: ""),
          effect.from(fn(dispatch) {
            render.set_preview(False)
            render.hold_clock(False)
            render.set_speed(model.speed)
            dispatch(Tick(render.clock_now()))
          }),
        )
        _ -> #(model, effect.none())
      }

    Restart ->
      case model.campaign, model.play {
        _, Off -> #(model, effect.none())
        _, Cleared -> #(model, effect.none())
        _, Finished -> #(model, effect.none())
        True, Won -> retry_level(model)
        True, Lost -> retry_level(model)
        _, _ -> #(
          Model(
            ..model,
            play: Ready,
            cuts: [],
            parked: -1,
            status: "",
            circuit_key: "",
          ),
          begin_round(model.speed),
        )
      }

    Next ->
      case model.campaign, model.play {
        True, Won -> advance(model)
        True, Lost -> advance(model)
        _, _ -> #(model, effect.none())
      }

    Again ->
      case model.play {
        Cleared -> show_level(fresh_run(model), 0)
        Finished -> show_level(fresh_run(model), 0)
        _ -> #(model, effect.none())
      }

    Faster ->
      case model.play {
        Cleared -> start_faster(model)
        Finished -> start_faster(model)
        _ -> #(model, effect.none())
      }

    Slower ->
      case model.campaign && model.play == Lost && model.speed >. slowest {
        True -> retry_level(Model(..model, speed: slower_speed(model.speed)))
        False -> #(model, effect.none())
      }

    CanvasClick(x, y, width, height) ->
      case model.play != Playing || width <=. 0.0 || height <=. 0.0 {
        True -> #(model, effect.none())
        False -> {
          let at =
            Point(x /. width *. 1000.0 -. 500.0, y /. height *. 1000.0 -. 500.0)
          let clock = render.clock_now()
          case
            circuit.cut(
              model.paths,
              model.cuts,
              at,
              model.shape_slider,
              clock,
              model.parked,
            )
          {
            circuit.Missed -> #(model, effect.none())
            circuit.Blocked -> #(
              Model(
                ..model,
                hint: case model.campaign && model.level > 2 {
                  True ->
                    "You can't cut the wire the ring is on. Move the shape slider onto another wire, then cut this one."
                  False ->
                    "You can't cut the wire the power is on. Cut a different wire, then slide the power onto that cut."
                },
                hint_at: clock,
              ),
              effect.none(),
            )
            circuit.Slashed(cuts) -> #(
              Model(..model, cuts: cuts, hint: "", circuit_key: ""),
              effect.from(fn(dispatch) { dispatch(Tick(clock)) }),
            )
          }
        }
      }
  }
}

// Draw the circuit for this clock. A win or a loss sticks until the next shape.
fn paint_frame(model: Model, clock: Float) -> #(Model, Effect(Msg)) {
  let model = case model.hint != "" && clock >. model.hint_at +. 20.0 {
    True -> Model(..model, hint: "")
    False -> model
  }
  let frame =
    circuit.present(
      model.paths,
      model.cuts,
      model.shape_slider,
      clock,
      model.parked,
    )
  let #(play, status, finished, streak, points, misses) = settle(model, frame)
  case
    frame.key == model.circuit_key
    && play == model.play
    && frame.parked == model.parked
  {
    True -> #(model, effect.none())
    False -> #(
      Model(
        ..model,
        circuit_key: frame.key,
        parked: frame.parked,
        status: status,
        play: play,
        streak: streak,
        points: points,
        last_gain: case play == Won && model.play != Won {
          True -> points - model.points
          False -> model.last_gain
        },
        misses: misses,
      ),
      effect.from(fn(_) {
        case finished {
          True -> {
            render.set_preview(False)
            render.hold_clock(True)
          }
          False -> Nil
        }
        render.set_drawing(frame.paths)
      }),
    )
  }
}

// A first-try win raises the streak. Points are 100 times the speed, and the
// streak multiplies that again. A miss, or a win after Retry, leaves it at 0.
fn settle(
  model: Model,
  frame: circuit.Frame,
) -> #(Play, String, Bool, Int, Int, Int) {
  case model.play {
    Playing ->
      case frame.outcome {
        circuit.Won ->
          case model.campaign {
            True -> {
              let streak = case model.first_try {
                True -> model.streak + 1
                False -> 0
              }
              #(
                Won,
                "",
                True,
                streak,
                model.points + score_gain(streak, model.speed),
                model.misses,
              )
            }
            False -> #(Won, "", True, model.streak, model.points, model.misses)
          }
        circuit.Lost ->
          case model.campaign {
            True -> #(Lost, "", True, 0, model.points, model.misses + 1)
            False -> #(Lost, "", True, model.streak, model.points, model.misses)
          }
        _ -> #(Playing, frame.message, False, model.streak, model.points, model.misses)
      }
    play -> #(play, "", False, model.streak, model.points, model.misses)
  }
}

// Run the open source. A successful drawing animates; `restart` plays it from
// the beginning, otherwise the clock stays where it is (shape-slider drags).
// A source that does not parse or evaluate shows its message and draws nothing.
fn show_drawing(model: Model, restart: Bool) -> #(Model, Effect(Msg)) {
  // Opening the sample circuit starts the set. Editing it leaves the set.
  let opening =
    restart && model.selected == levels.name && levels.is_opening(model.source)
  let model = case opening {
    True ->
      Model(
        ..model,
        shape_slider: 50,
        speed: forward_speed(model.speed),
        campaign: True,
        level: 0,
        streak: 0,
        first_try: True,
        parked: -1,
        points: 0,
        last_gain: 0,
        banner: "",
        misses: 0,
      )
    False ->
      case restart {
        True -> Model(..model, campaign: False)
        False -> model
      }
  }
  case run_source(model.shape_slider, model.source) {
    Ok(paths) -> {
      let cuts = case restart {
        True -> []
        False ->
          list.filter(model.cuts, fn(cut) {
            cut.0 >= 0 && cut.0 < list.length(paths)
          })
      }
      let play = case circuit.is_circuit(paths) {
        False -> Off
        True ->
          case restart {
            True -> Ready
            False ->
              case model.play {
                Off -> Ready
                Cleared -> Ready
                Finished -> Ready
                other -> other
              }
          }
      }
      let model = case play {
        Off -> Model(..model, campaign: False)
        _ -> model
      }
      #(
        Model(
          ..model,
          output: "",
          paths: paths,
          cuts: cuts,
          parked: case restart {
            True -> -1
            False -> model.parked
          },
          circuit_key: "",
          play: play,
          status: "",
        ),
        paint(model.speed, restart, play),
      )
    }
    Error(msg) -> #(
      Model(
        ..model,
        output: msg,
        paths: [],
        cuts: [],
        parked: -1,
        status: "",
        circuit_key: "",
        play: Off,
        campaign: False,
      ),
      clear_drawing(),
    )
  }
}

// Put up one shape of the set, aimed so the source starts on the wires.
fn show_level(model: Model, index: Int) -> #(Model, Effect(Msg)) {
  case levels.get(index) {
    Error(Nil) -> #(model, effect.none())
    Ok(level) ->
      case run_source(50, level.source) {
        Error(_) -> #(model, effect.none())
        Ok(paths) -> #(
          Model(
            ..model,
            source: level.source,
            shape_slider: 50,
            paths: paths,
            cuts: [],
            parked: -1,
            output: "",
            status: "",
            circuit_key: "",
            play: Ready,
            campaign: True,
            level: index,
            first_try: True,
          ),
          effect.batch([
            editor.mount(level.source, SetCode),
            begin_round(model.speed),
          ]),
        )
      }
  }
}

fn advance(model: Model) -> #(Model, Effect(Msg)) {
  let next = model.level + 1
  case next >= levels.count() {
    True -> finish_game(model)
    False -> show_level(model, next)
  }
}

// A finished set is one game. Keep the score if it is the best so far.
fn finish_game(model: Model) -> #(Model, Effect(Msg)) {
  let beat = model.points > model.best
  let best = case beat {
    True -> model.points
    False -> model.best
  }
  let banner = case beat {
    True -> high_score_line(model.points, model.best == 0)
    False -> ""
  }
  #(
    Model(
      ..model,
      play: case model.misses == 0 {
        True -> Cleared
        False -> Finished
      },
      best: best,
      banner: banner,
    ),
    case beat {
      True -> effect.from(fn(_) { data.save_best(best) })
      False -> effect.none()
    },
  )
}

fn start_faster(model: Model) -> #(Model, Effect(Msg)) {
  let speed = next_speed(model.speed)
  show_level(Model(..fresh_run(model), speed: speed), 0)
}

fn fresh_run(model: Model) -> Model {
  Model(
    ..model,
    streak: 0,
    first_try: True,
    misses: 0,
    points: 0,
    last_gain: 0,
    banner: "",
  )
}

fn score_gain(streak: Int, speed: Float) -> Int {
  // A retry still scores the base. A longer streak multiplies that again.
  let factor = case streak {
    0 -> 1
    n -> n * n
  }
  float.round(int.to_float(100 * factor) *. speed)
}

// Replay this shape and take back the points or the miss from its result.
fn retry_level(model: Model) -> #(Model, Effect(Msg)) {
  let #(points, misses) = case model.play {
    Won -> #(model.points - model.last_gain, model.misses)
    Lost -> #(model.points, int.max(0, model.misses - 1))
    _ -> #(model.points, model.misses)
  }
  #(
    Model(
      ..model,
      streak: 0,
      first_try: False,
      points: points,
      misses: misses,
      play: Ready,
      cuts: [],
      parked: -1,
      status: "",
      circuit_key: "",
    ),
    begin_round(model.speed),
  )
}

fn clear_drawing() -> Effect(Msg) {
  effect.from(fn(_dispatch) {
    render.hold_clock(False)
    render.set_preview(False)
    render.set_drawing([])
  })
}

// A new circuit waits, fully drawn, until Start. Other drawings play at once.
// A shape-slider change leaves the clock and the round where they are.
fn paint(speed: Float, restart: Bool, play: Play) -> Effect(Msg) {
  case restart {
    True ->
      case play {
        Ready -> begin_round(speed)
        _ ->
          effect.from(fn(dispatch) {
            render.reset_clock()
            render.hold_clock(False)
            render.set_preview(False)
            render.set_speed(speed)
            dispatch(Tick(0.0))
          })
      }
    False ->
      effect.from(fn(dispatch) {
        // A drawing that is no longer a circuit must not stay frozen on Start.
        case play {
          Off -> {
            render.hold_clock(False)
            render.set_preview(False)
          }
          _ -> Nil
        }
        dispatch(Tick(render.clock_now()))
      })
  }
}

// Show the whole circuit and hold the clock at the start.
fn begin_round(speed: Float) -> Effect(Msg) {
  effect.from(fn(dispatch) {
    render.reset_clock()
    render.hold_clock(True)
    render.set_preview(True)
    render.set_speed(speed)
    dispatch(Tick(0.0))
  })
}

// Replace the editor contents and animate that source. Mounting alone does
// not run the drawing; SetCode does.
fn open_editor(source: String) -> Effect(Msg) {
  effect.batch([
    editor.mount(source, SetCode),
    effect.from(fn(dispatch) { dispatch(SetCode(source)) }),
  ])
}

fn open_named(model: Model, name: String) -> #(Model, Effect(Msg)) {
  case list.key_find(model.drawings, name) {
    Ok(source) -> #(Model(..model, selected: name), open_editor(source))
    Error(_) -> #(model, effect.none())
  }
}

fn save_source(
  drawings: List(#(String, String)),
  selected: String,
  source: String,
) -> List(#(String, String)) {
  list.map(drawings, fn(drawing) {
    let #(name, previous) = drawing
    case name == selected {
      True -> #(name, source)
      False -> #(name, previous)
    }
  })
}

// ── View ──────────────────────────────────────────────────────────────────
//
// Two side-by-side panes: the code editor on the left and its rendered output on
// the right. The code column can be hidden to expand the right pane.

pub fn view(model: Model) -> Element(Msg) {
  let app_class = case model.code_open {
    True -> "app"
    False -> "app code-hidden"
  }
  // The code column still exists even when hidden (CSS collapses it) so the
  // mounted CodeMirror editor keeps its state across show/hide.
  html.div([attr.class(app_class)], [
    html.div([attr.class("code-col")], [
      editor.view_panel(ToggleCode),
    ]),
    view_anim(model),
  ])
}

fn view_anim(model: Model) -> Element(Msg) {
  html.div([attr.class("canvas-area")], [
    view_reveal_code(model),
    html.div([attr.class("drawing-menu")], [view_drawing_select(model)]),
    view_circuit(model),
    html.canvas([
      attr.id("animation-canvas"),
      attr.class("canvas"),
      on_canvas_click(),
    ]),
    view_controls(model),
    case model.output {
      "" -> element.none()
      msg -> html.pre([attr.class("output")], [html.text(msg)])
    },
  ])
}

fn view_circuit(model: Model) -> Element(Msg) {
  case model.campaign {
    True -> view_campaign(model)
    False -> view_one_circuit(model)
  }
}

fn view_one_circuit(model: Model) -> Element(Msg) {
  case model.play {
    Off -> element.none()
    Ready ->
      circuit_panel(
        "ready",
        list.append(
          [
            html.p([attr.class("circuit-lead")], [
              html.text("Press Start when you are ready."),
            ]),
            ..opening_rules()
          ],
          [circuit_button("start", "Start", Start)],
        ),
      )
    Playing ->
      circuit_panel("playing", [
        html.p([], [html.text(play_line(model))]),
        circuit_button("", "Restart", Restart),
      ])
    Won ->
      circuit_panel("won", [
        html.p([attr.class("circuit-result")], [html.text("You won")]),
        html.p([], [html.text("The bulb stayed dark.")]),
        circuit_button("", "Restart", Restart),
      ])
    Lost ->
      circuit_panel("lost", [
        html.p([attr.class("circuit-result")], [html.text("You lost")]),
        html.p([], [html.text("Power reached the bulb.")]),
        circuit_button("", "Restart", Restart),
      ])
    Cleared -> element.none()
    Finished -> element.none()
  }
}

fn view_campaign(model: Model) -> Element(Msg) {
  case model.play {
    Off -> element.none()
    Ready ->
      circuit_panel(
        "ready",
        list.append(
          [
            campaign_head(model),
            html.p([attr.class("circuit-lead")], [
              html.text("Press Start when you are ready."),
            ]),
            ..case model.level {
              0 ->
                list.append(opening_rules(), [
                  html.p([attr.class("skip")], [
                    html.text(
                      "Keep the streak going for longer to score more points! Try faster speeds to earn more points!",
                    ),
                  ]),
                ])
              1 | 2 -> [
                html.p([], [
                  html.text(
                    "These wires do not touch, so cutting one is enough. You cannot cut the wire the ring is on. Cut another wire, then move the ring onto that cut.",
                  ),
                ]),
              ]
              3 -> [
                html.p([], [
                  html.text(
                    "These two wires touch, so power can travel from one into the other. Slide the ring across, then cut the one it left. Cut both.",
                  ),
                ]),
              ]
              _ -> [
                html.p([], [
                  html.text(
                    "These three wires touch, so power can travel between them. You cannot cut the wire the ring is on. Cut all three.",
                  ),
                ]),
              ]
            },
          ],
          [circuit_button("start", "Start", Start)],
        ),
      )
    Playing ->
      circuit_panel("playing", [
        campaign_head(model),
        html.p([], [html.text(play_line(model))]),
        circuit_button("", "Restart", Restart),
      ])
    Won ->
      circuit_panel("won", [
        html.p([attr.class("circuit-result")], [html.text("You won")]),
        html.p([], [html.text(win_line(model.streak, model.last_gain))]),
        campaign_head(model),
        result_actions(model),
      ])
    Lost ->
      circuit_panel("lost", [
        html.p([attr.class("circuit-result")], [html.text("You lost")]),
        html.p([], [
          html.text(miss_line(model.level)),
        ]),
        html.p([], [html.text(slower_line(model.speed))]),
        campaign_head(model),
        loss_actions(model),
      ])
    Cleared ->
      circuit_panel("cleared", [
        html.p([attr.class("circuit-result")], [html.text("You cleared the set")]),
        score_report(model),
        html.p([], [html.text(faster_line(model))]),
        html.div([attr.class("circuit-actions")], [
          circuit_button("start", faster_label(model.speed), Faster),
          circuit_button("", "Same speed", Again),
        ]),
      ])
    Finished ->
      circuit_panel("finished", [
        html.p([attr.class("circuit-result")], [html.text("Set over")]),
        html.p([], [
          html.text("You missed " <> int.to_string(model.misses) <> "."),
        ]),
        score_report(model),
        html.p([], [html.text(faster_line(model))]),
        html.div([attr.class("circuit-actions")], [
          circuit_button("start", faster_label(model.speed), Faster),
          circuit_button("", "Same speed", Again),
        ]),
      ])
  }
}

fn loss_actions(model: Model) -> Element(Msg) {
  let slower = case model.speed >. slowest {
    True -> [circuit_button("", "Slower", Slower)]
    False -> []
  }
  html.div([attr.class("circuit-actions")], [
    circuit_button("start", next_label(model), Next),
    ..list.append(slower, [circuit_button("", "Retry", Restart)])
  ])
}

fn slower_line(speed: Float) -> String {
  case speed >. slowest {
    True -> "Try a slower speed. You get more time to cut."
    False -> "This is already the slowest speed."
  }
}

// Circuit Game plays forward only. Anything at or below zero starts at normal speed.
fn forward_speed(speed: Float) -> Float {
  case speed >. 0.0 {
    True -> float.clamp(speed, min: slowest, max: 3.0)
    False -> 1.0
  }
}

fn slower_speed(speed: Float) -> Float {
  float.max(slowest, speed -. 0.5)
}

fn result_actions(model: Model) -> Element(Msg) {
  html.div([attr.class("circuit-actions")], [
    circuit_button("start", next_label(model), Next),
    circuit_button("", "Retry", Restart),
  ])
}

fn next_label(model: Model) -> String {
  case model.level + 1 >= levels.count() {
    True -> "Finish"
    False -> "Next shape"
  }
}

fn campaign_head(model: Model) -> Element(Msg) {
  let name = case levels.get(model.level) {
    Ok(level) -> level.name
    Error(_) -> ""
  }
  html.p([attr.class("circuit-score")], [
    html.text(
      "Shape "
      <> int.to_string(model.level + 1)
      <> " of "
      <> int.to_string(levels.count())
      <> " · "
      <> name
      <> " · streak "
      <> int.to_string(model.streak)
      <> " · "
      <> int.to_string(model.points)
      <> " pts"
      <> case model.best > 0 {
        True -> " · best " <> int.to_string(model.best)
        False -> ""
      },
    ),
  ])
}

fn win_line(streak: Int, gain: Int) -> String {
  let pts = "+" <> int.to_string(gain) <> " pts at this speed."
  case streak {
    0 -> "Points, but the streak stays at 0. " <> pts
    1 -> "Streak 1. " <> pts
    2 -> "Two in a row. " <> pts
    3 -> "On a roll! 🔥 " <> pts
    4 -> "Heating up! 🔥 " <> pts
    _ -> "You are flying! 🔥 " <> pts
  }
}

fn miss_line(level: Int) -> String {
  case level % 3 {
    0 -> "Missed. The streak is back to 0. Retry still scores, without it."
    1 -> "That one got away. Streak is 0. A retry pays, but it will not streak."
    _ -> "Bulb lit, streak cleared. Retry for points, not for the streak."
  }
}

fn high_score_line(points: Int, first: Bool) -> String {
  case first {
    True ->
      case points % 3 {
        0 -> "Great job. New high score."
        1 -> "That's the mark to beat."
        _ -> "First one on the board."
      }
    False ->
      case points % 3 {
        0 -> "Great job. You beat your high score."
        1 -> "New best. The old score is done."
        _ -> "You just raised the bar."
      }
  }
}

fn game_tally(points: Int) -> String {
  let n = int.to_string(points)
  case points % 3 {
    0 -> "This game: " <> n <> "."
    1 -> "You finished on " <> n <> "."
    _ -> n <> " points this game."
  }
}

fn behind_line(points: Int, best: Int) -> String {
  let n = int.to_string(points)
  let top = int.to_string(best)
  case points % 3 {
    0 -> "This game: " <> n <> ". Best: " <> top <> "."
    1 -> "So close. " <> n <> " this time, best is " <> top <> "."
    _ -> n <> " points. The best is still " <> top <> "."
  }
}

fn score_report(model: Model) -> Element(Msg) {
  let headline = case model.banner == "" {
    False -> model.banner
    True -> behind_line(model.points, model.best)
  }
  html.div([], [
    html.p([attr.class("circuit-lead")], [html.text(headline)]),
    case model.banner == "" {
      False -> html.p([], [html.text(game_tally(model.points))])
      True -> element.none()
    },
  ])
}

fn faster_line(model: Model) -> String {
  let challenge = case model.best > 0 {
    True ->
      " Can you beat your last score, " <> int.to_string(model.best) <> "!?"
    False -> " Can you beat your last score!?"
  }
  "Keep the streak going for longer to score more points! Try faster speeds to earn more points!"
  <> challenge
}

fn faster_label(speed: Float) -> String {
  case next_speed(speed) >. speed {
    True -> "Faster"
    False -> "Play again"
  }
}

fn next_speed(speed: Float) -> Float {
  case speed >=. 3.0 {
    True -> speed
    False -> float.min(3.0, speed +. 1.0)
  }
}

fn play_line(model: Model) -> String {
  case model.hint {
    "" -> model.status
    text -> text
  }
}

fn opening_rules() -> List(Element(Msg)) {
  [
    html.p([attr.class("skip")], [
      html.text(
        "Click wires to cut them so power can't pass through them. The gold ring is the power source. You cannot cut the wire that the power source is currently on. Use the shape slider to move it to a different wire. Leave it on a wire that reaches the bulb and you lose.",
      ),
    ]),
    html.p([attr.class("skip")], [
      html.text(
        "If wires touch, power can travel from one into the other, so you have to cut every wire that reaches the bulb.",
      ),
    ]),
  ]
}

fn circuit_panel(kind: String, children: List(Element(Msg))) -> Element(Msg) {
  html.div([attr.class("circuit-panel " <> kind)], children)
}

fn circuit_button(kind: String, label: String, msg: Msg) -> Element(Msg) {
  let class = case kind {
    "" -> "circuit-btn"
    name -> "circuit-btn " <> name
  }
  html.button([attr.class(class), event.on_click(msg)], [html.text(label)])
}

fn view_controls(model: Model) -> Element(Msg) {
  html.div([attr.class("controls")], [
    view_slider(
      "shape",
      "shape-slider",
      "0",
      "100",
      "1",
      int.to_string(model.shape_slider),
      fn(v) {
        let assert Ok(n) = int.parse(v)
        SetShapeSlider(n)
      },
    ),
    view_slider(
      "speed",
      "speed-slider",
      case model.campaign {
        True -> "0.1"
        False -> "-3"
      },
      "3",
      "0.1",
      float.to_string(model.speed),
      fn(v) { SetSpeed(parse_rate(v)) },
    ),
  ])
}

// Range inputs often send whole numbers ("-3", "3") at the ends; Gleam's
// float.parse only accepts a decimal point, so fall back to int.parse.
fn parse_rate(value: String) -> Float {
  case float.parse(value) {
    Ok(rate) -> rate
    Error(_) -> {
      let assert Ok(n) = int.parse(value)
      int.to_float(n)
    }
  }
}

fn on_canvas_click() -> attr.Attribute(Msg) {
  event.on("click", {
    use x <- decode.subfield(["offsetX"], number())
    use y <- decode.subfield(["offsetY"], number())
    use width <- decode.subfield(["target", "clientWidth"], number())
    use height <- decode.subfield(["target", "clientHeight"], number())
    decode.success(CanvasClick(x, y, width, height))
  })
}

fn number() -> decode.Decoder(Float) {
  decode.one_of(decode.float, [decode.map(decode.int, int.to_float)])
}

fn view_drawing_select(model: Model) -> Element(Msg) {
  let saved =
    list.map(model.drawings, fn(drawing) {
      let #(name, _) = drawing
      html.option(
        [attr.value(name), attr.selected(name == model.selected)],
        name,
      )
    })
  html.select(
    [
      attr.class("drawing-select"),
      attr.attribute("data-test-id", "drawing-select"),
      attr.value(model.selected),
      event.on_change(SelectDrawing),
    ],
    list.append(saved, [
      html.option([attr.value(new_drawing)], "New drawing..."),
    ]),
  )
}

fn view_slider(
  label: String,
  test_id: String,
  min: String,
  max: String,
  step: String,
  value: String,
  on_input: fn(String) -> Msg,
) -> Element(Msg) {
  html.label([attr.class("control")], [
    html.span([attr.class("control-label")], [html.text(label)]),
    html.input([
      attr.type_("range"),
      attr.min(min),
      attr.max(max),
      attr.step(step),
      attr.value(value),
      attr.attribute("data-test-id", test_id),
      event.on_input(on_input),
    ]),
  ])
}

// The button that brings the code column back, overlaid on the top-left of the
// right pane. Nothing is rendered while the column is already showing (its own
// header holds the button that hides it).
fn view_reveal_code(model: Model) -> Element(Msg) {
  case model.code_open {
    True -> element.none()
    False ->
      html.button(
        [
          attr.class("icon-btn reveal-code"),
          attr.attribute("title", "Show code"),
          event.on_click(ToggleCode),
        ],
        [html.text("⟩")],
      )
  }
}

// ── Main ───────────────────────────────────────────────────────────────────────

pub fn main() -> Nil {
  let app = lustre.application(init, update, view)
  let assert Ok(_) = lustre.start(app, "#app", Nil)
  Nil
}
