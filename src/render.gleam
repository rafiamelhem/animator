//// Convert each shape into a list of points called a RenderPath.

import gleam/list
import shape.{type Path, type Point, Bulb, Line, Point, Wire}

/// One path as canvas.mjs setDrawing consumes it (field by field): the
/// polyline, stroke colour/width, and the start and end times (in tenths of a second)
/// between which the reveal runs — so the renderer's clock needs no shape
/// knowledge.
pub type RenderPath {
  RenderPath(
    points: List(Point),
    thickness: Float,
    color: String,
    start: Float,
    end: Float,
  )
}

// ── The canvas (canvas.mjs) ───────────────────────────────────────────────────

/// Replace the drawing being animated in the page's
/// `<canvas id="animation-canvas">` element. If that element doesn't appear within
/// about 10 seconds, this logs an error to the browser console. This keeps the
/// current time, so a drawing that replaces a finished one appears complete. To
/// animate it from the start, also call reset_clock.
@external(javascript, "./canvas.mjs", "setDrawing")
pub fn set_drawing(paths: List(RenderPath)) -> Nil

/// Set the animation's speed, as a multiple of its normal speed: 1.0 is normal and
/// is where it starts, 0.0 pauses, and a negative rate plays it backward.
/// Time stops at the start of the drawing and when its last path finishes, so
/// playing a finished drawing again takes a call to reset_clock.
@external(javascript, "./canvas.mjs", "setSpeed")
pub fn set_speed(rate: Float) -> Nil

/// Jump the animation back to its start, where the canvas is empty.
@external(javascript, "./canvas.mjs", "resetClock")
pub fn reset_clock() -> Nil

/// Stop the clock without changing the speed. Used so a circuit waits for Start.
@external(javascript, "./canvas.mjs", "holdClock")
pub fn hold_clock(held: Bool) -> Nil

/// Draw every path complete while the clock is held, so the circuit can be read.
@external(javascript, "./canvas.mjs", "setPreview")
pub fn set_preview(on: Bool) -> Nil

/// The animation clock, in tenths of a second.
@external(javascript, "./canvas.mjs", "clockNow")
pub fn clock_now() -> Float

/// Report the clock after every frame.
@external(javascript, "./canvas.mjs", "watchClock")
pub fn watch_clock(handler: fn(Float) -> Nil) -> Nil

pub fn render_path(path: Path, color: String) -> RenderPath {
  case path.shape {
    Line(a, b) ->
      RenderPath([a, b], path.thickness, color, path.start, path.end)
    Wire(a, b) ->
      RenderPath([a, b], path.thickness, color, path.start, path.end)
    Bulb(center) ->
      RenderPath(loop_points(center, 22.0), path.thickness, color, path.start, path.end)
  }
}

/// A closed octagon around center, used for the bulb and the power source.
pub fn loop_points(center: Point, radius: Float) -> List(Point) {
  let scaled =
    list.map(octagon, fn(step) {
      Point(center.x +. step.0 *. radius, center.y +. step.1 *. radius)
    })
  case scaled {
    [first, ..] -> list.append(scaled, [first])
    [] -> []
  }
}

// Unit octagon, so the bulb does not need sine and cosine.
const octagon = [
  #(1.0, 0.0),
  #(0.707, 0.707),
  #(0.0, 1.0),
  #(-0.707, 0.707),
  #(-1.0, 0.0),
  #(-0.707, -0.707),
  #(0.0, -1.0),
  #(0.707, -0.707),
]
