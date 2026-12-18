#import "deps.typ": cetz
#import "utils.typ"
#import "marks.typ" as Marks
#import "parsing.typ"
#import "paths.typ"
#import "nodes.typ" as Nodes
#import "debug.typ": debug-group, debug-level, get-debug
#import "edge-kinds.typ": EDGE_KINDS

#let DEFAULT_EDGE_STYLE = (
  stroke: (thickness: 0.048em, cap: "round"),
  extrude: (0,),
  marks: (),
  mark-scale: 1,
  join: "round",
  corner-radius: 2.5pt,
  miter-limit: 4.0,
  snap-method: "trim",
  decorate: (
    kind: none,
    amplitude: 5,
    wavelength: 10,
    // smooth/shorten: (start, end)
    // auto means depending on presence of mark
    smooth: (auto, auto),
    shorten: (auto, auto),
  ),
  crossing-fill: white,
  crossing-thickness: 3,
  layer: -1,
)


#let draw-label-at-anchor(
  ctx,
  anchors,
  label,
  debug: false,
) = {
  import cetz.vector

  let info = anchors(label.pos, return-info: true)

  let tangent-angle = calc.atan2(info.vel.at(0), info.vel.at(1))

  if label.anchor != auto {
    if label.side != auto {
      utils.error(
        "label options `anchor: #0` and `side: #1` cannot be used together; one must be `auto`",
        repr(label.anchor),
        repr(label.side),
      )
    }
    // anchor is set explicitly; don't deduce anchor from side
    label.side = none
  }

  // 1. resolve label.angle to angle
  if type(label.angle) == alignment {
    label.angle = (
      tangent-angle
        - (
          right: 0deg,
          top: 90deg,
          left: 180deg,
          bottom: 270deg,
        ).at(repr(label.angle))
    )
  } else if label.angle == auto {
    if calc.abs(tangent-angle) > 90deg {
      label.angle = tangent-angle + 180deg
    } else {
      label.angle = tangent-angle
    }
    if label.anchor == auto {
      label.anchor = utils.angle-to-anchor(label.angle)
    }
  }

  if type(label.angle) != angle {
    utils.error("invalid label angle: #0", label.angle)
  }

  // 2. resolve label.side to boolean or none/center and resolve anchor
  if label.side == auto {
    // automatically choose label side so that...
    let is-curving = vector.len(info.accel) > 1e-5
    if is-curving {
      // ...if the edge is curved, label is on the outer side
      let cross = info.accel.at(0) * info.vel.at(1) - info.accel.at(1) * info.vel.at(0)
      label.side = 0 < cross
    } else {
      // ...if edge is straight, label is generally north of it
      label.side = top
    }
  }

  if type(label.side) == alignment {
    let v = (0, 0)
    if label.side.x == right { v.first() = +1 }
    if label.side.x == left { v.first() = -1 }
    if label.side.y == top { v.last() = +1 }
    if label.side.y == bottom { v.last() = -1 }
    if v == (0, 0) {
      if label.side == alignment.start {
        label.anchor = utils.angle-to-anchor(tangent-angle)
      } else if label.side == alignment.end {
        label.anchor = utils.angle-to-anchor(tangent-angle + 180deg)
      } else {
        label.anchor = "center"
      }
      label.side = center
    } else {
      label.side = utils.wrap-angle-180(calc.atan2(..v) - tangent-angle) > -1deg
    }
  }

  if type(label.side) == bool {
    let delta = if label.side { -90deg } else { +90deg }
    label.anchor = utils.angle-to-anchor(tangent-angle + delta - label.angle)
  }

  if label.fill == auto {
    label.fill = if label.anchor == "center" { white }
  }

  let pt = info.point
  if info.multi-stroke-points != none and label.anchor != "center" {
    // edge has multiple strokes, so choose the "outermost" stroke
    // to anchor the label to, or the stroke which is most in the
    // direction of the label at that point
    let a = utils.thing-to-angle(label.anchor)
    let dir = (calc.cos(a), calc.sin(a), 0)
    pt = info.multi-stroke-points.sorted(key: pt => vector.dot(pt, dir)).first()
  }
  pt = cetz.util.revert-transform(ctx.transform, pt)

  let body = box(
    label.body,
    baseline: horizon,
    outset: 2pt,
    fill: label.fill,
    stroke: if debug-level(debug, "edge.label") { purple.transparentize(50%) + 0.25pt },
  )

  cetz.draw.content(
    pt,
    body,
    anchor: label.anchor,
    angle: label.angle,
    padding: label.sep,
    name: "label",
  )

  if debug-level(debug, "edge.label") {
    debug-group({
      cetz.draw.circle(pt, radius: 1pt, fill: purple.transparentize(50%), stroke: none)
    })
  }
}


#let apply-decorations(
  ctx,
  obj,
  stroke: 1pt,
  kind: "wave",
  smooth: 1,
  shorten: .5,
  amplitude: 8,
  wavelength: 10,
  total-length: 0,
) = {
  assert(utils.is-cetz(obj))
  if kind == none {
    return obj
  }
  let kinds = (
    wave: cetz.decorations.wave,
    zigzag: cetz.decorations.zigzag,
    coil: cetz.decorations.coil,
    square: cetz.decorations.square,
    "~": cetz.decorations.wave,
  )
  if kind not in kinds {
    utils.error("unknown decoration kind #0. Try #..1", repr(kind), kinds.keys())
  }
  let decorate-fn = kinds.at(kind)

  // sigmoid of x/d
  let σ(x, d) = {
    if d == 0 { float(x >= 0) } else if x / d > 10 { return 1. } else {
      let e = calc.exp(x / d)
      e / (1 + e)
    }
  }

  let unit-length = ctx.length.to-absolute()
  let thickness = utils.get-thickness(stroke).to-absolute()
  let amplitude = utils.to-length(amplitude, units-of: thickness)
  let wavelength = utils.to-length(wavelength, units-of: thickness, ratios-of: total-length, to-float: unit-length)

  let (t0-short, t1-short) = utils
    .as-pair(shorten)
    .map(utils.to-length.with(ratios-of: total-length, units-of: wavelength / total-length, to-float: unit-length))
  let (t0-smooth, t1-smooth) = utils
    .as-pair(smooth)
    .map(utils.to-length.with(ratios-of: total-length, units-of: wavelength / total-length, to-float: unit-length))

  // https://www.desmos.com/CALCULATOR/dz7ju1havq
  let amplitude-fn(t) = {
    t = float(t)
    let c = 2
    (
      amplitude
        * σ(c * (2 * (t - t0-smooth) - t0-short), t0-smooth)
        * σ(c * (2 * (1 - t - t1-smooth) - t1-short), t1-smooth)
    )
  }

  decorate-fn(
    obj,
    amplitude: amplitude-fn,
    stroke: stroke,
    segment-length: wavelength,
    name: "f",
  )
}


/// Apply edge effects to a CeTZ drawable.
/// These effects include path extrusion and shortening,
/// mark and label placement, and edge snapping (cutting
/// the path at its intersections with target drawables).
/// [internal]
#let apply-edge-effects(
  ctx,
  element,
  stroke: 1pt,
  labels: (),
  marks: (),
  extrude: (0,),
  shift: 0,
  shorten: (0, 0),
  ..extra-path-effect-args,
  debug: false,
  decorate: none,
  crossing-stroke: none,
) = {
  import cetz: path-util, util.resolve-number

  assert(utils.is-cetz-element(element))
  assert.eq(element.drawables.len(), 1)
  let drawable = element.drawables.first()

  shorten = shorten.map(s => resolve-number(ctx, s))
  if shorten.any(s => s != 0) {
    let path = drawable.segments
    drawable.segments = path-util.shorten-to(path, shorten)
  }

  let (shorten-start, shorten-end, marks) = Marks.draw-marks-on-path(
    ctx,
    drawable.segments,
    marks,
    stroke: stroke,
    extrude: extrude,
    shift: shift,
    debug: debug,
  )

  let (drawables, anchors) = paths.drawable-path-effect(
    ctx,
    drawable,
    shorten-start: shorten-start,
    shorten-end: shorten-end,
    stroke: stroke,
    fill: none,
    extrude: extrude,
    shift: shift,
    ..extra-path-effect-args,
  )

  let total-length = drawables.map(d => path-util.length(d.segments)).sum(default: 0.)

  if decorate != none {
    // panic("todo")
    // TODO
    let obj = (ctx => (ctx: ctx, drawables: drawables),)
    let (new-obj,) = apply-decorations(
      ctx,
      obj,
      total-length: total-length,
      stroke: stroke,
      kind: decorate.kind,
      amplitude: decorate.amplitude,
      wavelength: decorate.wavelength,
      smooth: decorate.smooth,
      shorten: decorate.shorten,
    )
    drawables = new-obj(ctx).drawables
  }

  if crossing-stroke != none {
    let crossing = element.drawables.map(path => {
      path.stroke = utils.stroke-to-dict(crossing-stroke)
      path
    })
    (ctx => (ctx: ctx, drawables: crossing),)
  }

  (ctx => (ctx: ctx, name: element.name, anchors: anchors, drawables: drawables),)

  marks

  for label in labels {
    draw-label-at-anchor(ctx, anchors, label, debug: debug)
  }
}


#let find-snapping-drawables(ctx, nodes, edge) = {
  // Import before creating the callbacks so they don't capture all of CeTZ
  // and Nodes for every edge.
  import cetz: process, vector
  import Nodes: draw-node-snapping-outline

  // TODO: memoise this and store in node itself??
  let node-drawables(node, outset) = {
    if outset == auto { outset = node.style.outset }
    let objs = draw-node-snapping-outline(ctx, node, node.pos, outset)
    return process.many(ctx, objs).drawables
  }

  return (0, -1).map(i => {
    // first and last index
    let snap-to = edge.snap-to.at(i)
    let pos = edge.vertices.at(i)
    let outset = edge.style.outset.at(i)

    let target-drawables
    if type(snap-to) == str {
      // look up fletcher or cetz node by name
      let node = nodes.find(n => n.name == snap-to)
      if node != none {
        target-drawables = node-drawables(node, outset)
      } else if snap-to in ctx.nodes {
        target-drawables = ctx.nodes.at(snap-to).drawables
      } else {
        utils.error("in edge `snap-to`, node #0 not found", repr(snap-to))
      }
    } else if snap-to == auto {
      // find fletcher nodes nearby
      let dist(node) = vector.dist(node.pos, pos)
      let node = nodes
        .filter(n => {
          let r = vector.len(vector.sub(n.bounds.high, n.bounds.low))
          n.snap and dist(n) <= r / 2
        })
        .sorted(key: dist)
        .at(0, default: none)
      if node != none {
        target-drawables = node-drawables(node, outset)
      }
    }

    return target-drawables
  })
}

#let apply-pre-snapping-adjustments(ctx, edge, snap-objects) = {
  let spec = EDGE_KINDS.at(edge.shape.kind, default: (:))
  if "pre-snapping-adjust" in spec {
    return (spec.pre-snapping-adjust)(edge, snap-objects)
  }
  edge
}

/// Draw an edge's shape through its vertices, before snapping and edge effects.
/// [internal]
#let get-edge-drawable(ctx, edge) = {
  let objs = (edge.shape.draw)(edge.shape.args, edge.vertices)
  if objs.len() != 1 { utils.error("edge.draw should return a single CeTZ object") }
  let (drawables,) = cetz.process.element(ctx, objs.first())
  if drawables.len() != 1 { utils.error("edge.draw should return a single drawable") }
  drawables.first()
}

/// Whether an edge applies its @edge-shift by moving its vertices before snapping.
///
/// This needs a start and an end vertex that the edge's kind draws the path through, which
/// excludes single-vertex edges such as loops and edges wrapping CeTZ objects. Those apply a
/// single shift as a path effect after snapping instead.
/// [internal]
#let shifts-vertices(edge) = {
  let single-vertex = EDGE_KINDS.at(edge.shape.kind, default: (:)).at("n-vertices", default: none) == 1
  edge.vertices.len() >= 2 and not single-vertex and edge.shape.kind != "cetz"
}

/// Move the vertices of an edge sideways by its @edge-shift, a pair `(start, end)`.
///
/// Positive shifts move the edge to the left of its direction of travel. A polyline (a
/// `line` edge with three or more vertices) offsets its first leg by `start` and its last leg by
/// `end`, and leaves the legs between in place. Each corner moves to where its two offset legs
/// meet, so every leg stays parallel to where it was. Any other edge moves only its end vertices,
/// each perpendicular to the path's direction at that end, and its kind redraws the path through
/// them: an arc keeps its bend angle, so equal shifts give a concentric arc.
///
/// The vertices move before snapping, so a shifted edge still meets the outline of the node it
/// snaps to.
/// [internal]
#let shift-vertices(ctx, edge) = {
  // resolved shifts are multiples of the stroke thickness; convert them to canvas units
  let thickness = edge.style.stroke.thickness.to-absolute()
  let (start, end) = edge.style.shift.map(s => s * thickness / ctx.length)

  // Work in the drawable's coordinates, where the side of a path is defined.
  let to-drawable(pt) = cetz.util.apply-transform(ctx.transform, pt)
  let to-vertex(pt) = cetz.util.revert-transform(ctx.transform, pt)
  // the unit vector to the left of a straight segment, to which a positive shift moves it
  let side(direction) = {
    let (dx, dy, ..) = direction
    if dx == 0 and dy == 0 { return (0., 0., 0.) }
    cetz.vector.norm((-dy, dx, 0.))
  }
  let offset(pt, normal, distance) = cetz.vector.add(pt, cetz.vector.scale(normal, distance))

  let n = edge.vertices.len()
  if edge.shape.kind != "line" or n == 2 {
    let (dir-start, dir-end) = paths.end-directions(get-edge-drawable(ctx, edge))
    let (first, .., last) = edge.vertices.map(to-drawable)
    edge.vertices.first() = to-vertex(offset(first, side(dir-start), start))
    edge.vertices.last() = to-vertex(offset(last, side(dir-end), end))
    return edge
  }

  let pts = edge.vertices.map(to-drawable)
  let normals = range(n - 1).map(i => side(cetz.vector.sub(pts.at(i + 1), pts.at(i))))
  let distances = (start, ..(0,) * (n - 3), end)

  // the point offset by `d1` along `n1` and by `d2` along `n2` from the corner at `pt`
  let corner(pt, (n1, d1), (n2, d2)) = {
    let det = n1.at(0) * n2.at(1) - n1.at(1) * n2.at(0)
    if calc.abs(det) < 1e-6 {
      // the legs are parallel or one has zero length
      return if n1 == (0., 0., 0.) { offset(pt, n2, d2) } else { offset(pt, n1, d1) }
    }
    let x = (d1 * n2.at(1) - n1.at(1) * d2) / det
    let y = (n1.at(0) * d2 - n2.at(0) * d1) / det
    cetz.vector.add(pt, (x, y, 0.))
  }

  // each leg's offset direction and distance
  let legs = normals.zip(distances)
  edge.vertices = (
    offset(pts.first(), ..legs.first()),
    ..range(1, n - 1).map(i => corner(pts.at(i), legs.at(i - 1), legs.at(i))),
    offset(pts.last(), ..legs.last()),
  ).map(to-vertex)
  edge
}

#let apply-edge-snapping(ctx, edge, drawable, snap-to) = {
  let get-edge-drawable = get-edge-drawable.with(ctx)

  let old-drawable = drawable

  let (snap-start, snap-end) = snap-to
  let (method-start, method-end) = edge.style.snap-method

  if snap-start != none and method-start == "move" {
    let pts = paths.intersections(drawable, snap-start)
    if pts.len() > 0 {
      let (pt, index) = pts.first()
      edge.vertices.first() = cetz.util.revert-transform(ctx.transform, pt)
      drawable = get-edge-drawable(edge)
    }
  }

  if snap-end != none and method-end == "move" {
    let pts = paths.intersections(old-drawable, snap-end)
    if pts.len() > 0 {
      let (pt, index) = pts.last()
      edge.vertices.last() = cetz.util.revert-transform(ctx.transform, pt)
      drawable = get-edge-drawable(edge)
    }
  }

  if snap-start != none and method-start == "trim" {
    drawable = paths.trim-to-intersection(drawable, snap-start, trim: "start")
  }

  if snap-end != none and method-end == "trim" {
    drawable = paths.trim-to-intersection(drawable, snap-end, trim: "end")
  }

  return drawable
}


#let draw-edge(ctx, edge) = {
  let snap-objects = find-snapping-drawables(ctx, ctx.shared-state.fletcher.nodes, edge)

  edge = apply-pre-snapping-adjustments(ctx, edge, snap-objects)

  // Shifting the vertices leaves no shift for the path effects below.
  if shifts-vertices(edge) {
    edge.style.shift = utils.as-pair(edge.style.shift)
    if edge.style.shift != (0, 0) { edge = shift-vertices(ctx, edge) }
    edge.style.shift = 0
  } else if type(edge.style.shift) == array {
    utils.error(
      "`shift` can be a pair `(start, end)` only for edges with a start and an end vertex; got a #0 edge. Use a single shift instead.",
      edge.shape.kind,
    )
  }

  let drawable = get-edge-drawable(ctx, edge)

  // CETZ 0.5.3: removed element
  let element = (
    name: edge.name,
    drawables: (drawable,),
  )

  if debug-level(edge.debug, "edge.snap") {
    // show where edge would be drawn without any snapping
    debug-group(layer: 10, {
      (
        ctx => (
          ctx: ctx,
          drawables: drawable
            + (
              stroke: (thickness: 0.5pt, paint: purple.transparentize(50%)),
              fill: none,
            ),
        ),
      )
    })
  }

  drawable = apply-edge-snapping(ctx, edge, drawable, snap-objects)
  element.drawables.first() = drawable

  let crossing-stroke
  if edge.crossing == true {
    crossing-stroke = stroke((
      paint: edge.style.crossing-fill,
      thickness: utils.to-length(
        edge.style.crossing-thickness,
        units-of: edge.style.stroke.thickness,
      ),
    ))
  }

  let scene = apply-edge-effects(
    ctx,
    element,
    stroke: edge.style.stroke,
    extrude: edge.style.extrude,
    shift: edge.style.shift,
    shorten: edge.style.shorten,
    marks: edge.style.marks,
    decorate: edge.style.decorate,
    labels: edge.labels,
    corner-radius: edge.style.corner-radius,
    join: edge.style.join,
    miter-limit: edge.style.miter-limit,
    debug: edge.debug,
    crossing-stroke: crossing-stroke,
  )

  if debug-level(edge.debug, "edge.snap") {
    // visualise the drawables that the edge is supposed to snap to
    debug-group((
      ctx => {
        let (snap-start, snap-end) = snap-objects
        let drawables = ()
        if snap-start != none and debug-level(edge.debug, "edge.snap.from") {
          drawables += snap-start.map(path => {
            path.stroke = green.transparentize(30%)
            path.fill = green.transparentize(80%)
            path
          })
        }
        if snap-end != none and debug-level(edge.debug, "edge.snap.to") {
          drawables += snap-end.map(path => {
            path.stroke = red.transparentize(30%)
            path.fill = red.transparentize(80%)
            path
          })
        }
        return (
          ctx: ctx,
          drawables: drawables,
        )
      },
    ))
  }

  if edge.style.layer != 0 {
    scene = cetz.draw.on-layer(edge.style.layer, scene)
  }

  scene
}

#let ignore-no-flip-coords(c) = {
  if type(c) == dictionary and "no-flip" in c {
    let (no-flip, ..rest) = c
    rest
  } else {
    c
  }
}

#let resolve-edge-styles(ctx, data) = {
  import cetz.util: resolve-number
  import Marks: resolve-mark

  // resolve styles
  let ctx-style = ctx.style.at("edge", default: (:))
  if "stroke" in ctx-style {
    // strokes must be dictionaries to enable folding
    ctx-style.stroke = utils.stroke-to-dict(ctx-style.stroke)
  }
  data.style = cetz.styles.resolve(
    ctx-style,
    base: DEFAULT_EDGE_STYLE,
    merge: data.style,
  )

  // resolve lengths to numbers
  data.style.outset = utils
    .as-pair(data.style.outset)
    .map(x => {
      if x == auto { x } else { resolve-number(ctx, x) }
    })

  // resolve extrude to multiples of edge thickness
  data.style.extrude = utils
    .one-or-array(
      data.style.extrude,
      types: (length, float, int),
    )
    .map(utils.to-length.with(
      to-float: data.style.stroke.thickness.to-absolute(),
    ))
    .sorted()

  let shift-to-length = utils.to-length.with(to-float: data.style.stroke.thickness.to-absolute())
  data.style.shift = if type(data.style.shift) == array {
    if data.style.shift.len() != 2 {
      utils.error("`shift` must be a single shift or a pair `(start, end)`; got #0", data.style.shift)
    }
    data.style.shift.map(shift-to-length)
  } else {
    shift-to-length(data.style.shift)
  }

  // resolve marks
  let all-mark-styles = {
    // Marks.MARKS.get()
    Marks.DEFAULT_MARKS
    ctx.style.at("fletcher-marks", default: (:))
  }
  data.style.marks = data.style.marks.map(mark => {
    mark.scale = mark.at("scale", default: 1) * float(data.style.mark-scale)
    mark.edge-extrude = data.style.extrude
    resolve-mark(mark, all-mark-styles)
  })

  // validate some styles
  data.style.snap-method = utils
    .as-pair(data.style.snap-method)
    .map(m => {
      let options = ("trim", "move")
      if m not in options { utils.error("Snapping method must be #..1; got #0", repr(m), options) }
      m
    })

  // resolve edge decoration parameters
  let decorate = data.style.decorate
  decorate.shorten = utils.as-pair(decorate.shorten)
  decorate.smooth = utils.as-pair(decorate.smooth)
  let terminal-marks = (0, 1).map(pos => data.style.marks.find(m => m.pos == pos))
  decorate.smooth = decorate.smooth.zip(terminal-marks, exact: true).map(((s, m)) => {
    if s != auto { return s }
    if m == none { 0 } else { 1 }
  })
  decorate.shorten = decorate.shorten.zip(terminal-marks, exact: true).map(((s, m)) => {
    if s != auto { return s }
    if m == none { 0 } else { 1 }
  })
  data.style.decorate = decorate

  // resolve edge shape args
  let spec = EDGE_KINDS.at(data.shape.kind, default: (:))
  if "validate-args" in spec {
    data.shape.args = (spec.validate-args)(ctx, data.shape.args)
  }

  return data
}

#let _edge(
  vertices: (),
  style: (:),
  labels: (),
  snap-to: (auto, auto),
  name: none,
  shape: none,
  crossing: false,
  debug: auto,
) = {
  import cetz.coordinate

  let data = (
    class: "edge",
    vertices: vertices,
    style: style.pairs().filter(((k, v)) => v != auto).to-dict(),
    labels: labels,
    snap-to: snap-to,
    name: name,
    shape: shape,
    crossing: crossing,
  )

  cetz.draw.get-ctx(ctx => {
    let data = data
    data.debug = get-debug(ctx, debug)

    if "fletcher" not in ctx.shared-state {
      ctx.shared-state.fletcher = (
        pass: none,
        nodes: (),
      )
    }
    let fletcher-ctx = ctx.shared-state.fletcher

    let dummy-anchor-handler = (ctx => (ctx: ctx, name: name, anchors: _ => utils.nans),)

    if fletcher-ctx.pass == "layout" {
      // only nodes are collected during the layout pass
      dummy-anchor-handler
      return
    }
    if fletcher-ctx.pass == "placement" {
      // edges can't be drawn until after all nodes are placed
      // because they can snap to future nodes
      dummy-anchor-handler
      return
    }

    data = resolve-edge-styles(ctx, data)

    if fletcher-ctx.pass == "final" {
      // if edge appears in a flexigrid, interpret coordinates in uv system by default
      data.vertices = data.vertices.map(utils.interpret-as-uv)
    } else {
      // resolve normally, ignoring special no-flip coordinates specific to flexigrids
      data.vertices = data.vertices.map(ignore-no-flip-coords)
    }

    // resolve auto vertices to prev/next node
    let (first, .., last) = data.vertices
    if fletcher-ctx.pass == "final" {
      let i = fletcher-ctx.current-node
      if first == auto and i > 0 {
        first = fletcher-ctx.nodes.at(i - 1).pos
      }
      if last == auto and i < fletcher-ctx.nodes.len() {
        last = fletcher-ctx.nodes.at(i).pos
      }
    }
    // give reasonable defaults rather than panic
    if first == auto { first = () }
    if last == auto { last = (rel: (1, 0)) }
    data.vertices.first() = first
    data.vertices.last() = last

    // snap to cetz nodes if first/last vertex is a node name
    if type(first) == str and data.snap-to.first() == auto {
      if first in ctx.nodes { data.snap-to.first() = first }
    }
    if type(last) == str and data.snap-to.last() == auto {
      if last in ctx.nodes { data.snap-to.last() = last }
    }

    // resolve vertex coordinate expressions
    // discard ctx because we do not want to update ctx.prev.pt
    // edge vertices should never affect nodes with relative positions
    let (_, ..vertices) = coordinate.resolve(ctx, ..data.vertices)
    data.vertices = vertices

    draw-edge(ctx, data)
  })
}


#let interpret-marks-arg(marks) = {
  if marks == none {
    (marks: ())
  } else if type(marks) == array {
    (marks: Marks.interpret-marks(marks))
  } else if type(marks) in (str, symbol) {
    let (marks, options) = parsing.parse-mark-shorthand(marks)
    (marks: Marks.interpret-marks(marks), ..options)
  } else {
    utils.error("Could not interpret marks argument: #0", marks)
  }
}



/// Deduce the edge kind from the named arguments supplied to `edge()`,
/// with helpful error reporting for unrecognized options.
/// This is responsible for handling all other named arguments to `edge()`.
#let determine-edge-kind(named, options) = {
  let (kind, draw, args) = options.shape
  if kind != auto { return (:) }

  let named-arg-suggestion = none
  for (spec-kind, spec) in EDGE_KINDS {
    if "required" not in spec { continue }
    let has-all-required = spec.required.all(n => n in named)
    let has-some-optional = spec.at("optional", default: (:)).keys().any(n => n in named)

    if spec.required.len() > 0 and has-all-required {
      kind = spec-kind
      break
    } else if has-all-required and has-some-optional {
      kind = spec-kind
      break
    } else if spec.required.any(n => n in named) {
      named-arg-suggestion = (kind: kind, args: spec.required)
    }
  }

  if kind != auto {
    let spec = EDGE_KINDS.at(kind)

    for arg in spec.required { args.insert(arg, named.remove(arg)) }

    for (arg, default) in spec.optional {
      if arg in named { args.insert(arg, named.remove(arg)) } else { args.insert(arg, default) }
    }

    draw = spec.draw

    let error-wrong-n-vertices() = utils.error({
      kind
      " edges (with "
      spec.required.map(repr).join(", ")
      " arguments) require exactly "
      repr(spec.n-vertices)
      " vertices; got "
      repr(options.vertices)
    })

    if "n-vertices" in spec {
      if spec.n-vertices == 1 {
        if options.vertices.last() != auto {
          error-wrong-n-vertices()
        }
        options.vertices.last() = ()
      } else if options.vertices.len() != spec.n-vertices {
        error-wrong-n-vertices()
      }
    }
  }

  // any left over named arguments are unrecognized
  if named.len() > 0 {
    let hint = if named-arg-suggestion != none {
      " For "
      named-arg-suggestion.kind
      " edges, also specify "
      named-arg-suggestion.args.filter(n => n not in named).map(repr).join(", ", last: " and ")
      "."
    }
    if hint == none and type(kind) == str and kind in EDGE_KINDS {
      let spec = EDGE_KINDS.at(kind)
      hint = {
        " Options for " + kind + " edges: "
        (spec.required + spec.optional.keys()).map(repr).join(", ")
      }
    }
    utils.error("Unknown edge argument #..0." + hint, named.keys())
  }

  // fallback
  if kind == auto {
    kind = "line"
    draw = EDGE_KINDS.line.draw
  }

  return (
    vertices: options.vertices,
    shape: (
      kind: kind,
      args: args,
      draw: draw,
    ),
  )
}

// consumes `label-*` named arguments and validates
#let interpret-label-args(options, named) = {
  let default-spec = (
    body: none,
    pos: 50%,
    side: auto,
    sep: 3pt,
    angle: 0deg,
    fill: auto,
    anchor: auto,
  )

  let label-args = (options + named).pairs().filter(((k, v)) => k.starts-with("label-")).to-dict()
  for (arg, val) in label-args {
    let suffix = arg.trim("label-", at: start)
    if suffix in default-spec {
      default-spec.at(suffix) = val
    } else {
      let possible-options = default-spec.keys().map(o => "label-" + o)
      utils.error("invalid option #0. Try #..1", repr(arg), possible-options)
    }
  }

  let as-label-spec(x) = {
    if x == none {
      return none
    } else if type(x) == dictionary {
      let spec = default-spec
      for (k, v) in x {
        if k in spec { spec.at(k) = v } else {
          utils.error("invalid label property #0. Try: #..1", repr(k), spec.keys())
        }
      }
      return spec
    } else {
      return as-label-spec((body: x))
    }
  }

  let spec = utils.one-or-array(options.label).map(as-label-spec).filter(l => l != none)

  // validate values
  spec = spec.map(s => {
    if type(s.side) not in (alignment, bool, type(auto)) {
      utils.error("label side should be an alignment, bool or auto; got #1 (#0).", type(s.side), repr(s.side))
    }
    if type(s.angle) not in (angle, alignment, type(auto)) {
      utils.error("label angle should be an angle, alignment or auto; got #1 (#0).", type(s.angle), repr(s.angle))
    }
    if s.pos == auto {
      s.pos = if s.side == start { 0% } else if s.side == end { 100% } else { 50% }
    }
    s
  })

  return spec
}

#let interpret-decorate-arg(it) = {
  if it in (auto, none) { return it }
  if type(it) == str { it = (kind: it) }
  if type(it) != dictionary {
    utils.error("edge `decorate` option should be a string, dictionary or none; got #0", it)
  }
  let valid = DEFAULT_EDGE_STYLE.decorate.keys()
  let invalid = it.keys().filter(k => k not in valid)
  if invalid.len() > 0 {
    utils.error("unknown key `#0` in edge `decorate` option: Try #..1", invalid.first(), valid)
  }
  return it
}

/// Draw a path with arrow marks, labels, and automatic snapping to nodes.
#let edge(
  /// An edge's positional arguments may specify:
  /// - the edge's @edge-vertices, each given as a CeTZ coordinate;
  /// - the CeTZ path to apply edge marks, styles, and labels to;
  /// - the edge's @edge-marks, e.g., `"->"` or `"solid=/=solid"`;
  /// - the body content of an edge @edge-label, e.g., `$f$`; or
  /// - some other style flags (#fletcher.edges.parsing.EDGE_FLAGS.keys().map(raw).join[, ]).
  ///
  /// Vertex coordinates come first but are optional:
  ///
  /// ```typc
  /// edge(from, to, ..) // explicit start and end
  /// edge(to, ..) == edge(auto, to, ..) // start from previous node
  /// edge(..) == edge(auto, auto, ..) // between previous and next nodes
  /// edge(from, v1, v2, ..vs, to, ..) // multiple vertices
  /// edge(from, "->", to) // for two vertices, marks can go in the middle
  /// ```
  ///
  /// Vertices after the first one can be relative coordinate shorthand
  /// strings containing the characters
  /// ${#"lrudtbnesw".clusters().map(raw).join($, $)}$ or commas, e.g., `edge((0,0), "u,rr,d")`.
  ///
  /// If applying edge effects to a CeTZ path, no vertices should be given and the path should be the first argument:
  ///
  /// ```typc
  /// edge(cetz.draw.bezier(..), "<->") // add marks to a cetz path
  /// ```
  ///
  /// If given as positional arguments, an edge's @edge-marks and @edge-label
  /// are disambiguated based on their types.
  /// For example, the following are equivalent:
  /// ```typc
  /// edge(.., $f$, "->")
  /// edge(.., "->", $f$)
  /// edge(.., $f$, marks: "->")
  /// edge(.., "->", label: $f$)
  /// edge(.., label: $f$, marks: "->")
  /// ```
  /// -> coord | str | content
  ..args,
  /// Array of coordinates for the edge.
  ///
  /// Vertices can also be specified as leading positional arguments
  /// (so `edge((0,1), (1,1), $f$, ..)` is the same as `edge($f$, vertices: ((0,1), (1,1)), ..)`).
  /// -> array
  vertices: (),
  /// Stroke style for the edge.
  ///
  /// The default thickness matches the thickness of the $->$ symbol in the default
  /// math font with the current text size.
  ///
  /// The default stroke style can be set with the `edge-stroke` option of @diagram
  /// or with `cetz.draw.set-style(edge: (stroke: ..))`.
  /// -> stroke
  stroke: auto,
  /// Set the dash property of the current stroke style.
  ///
  /// You can also set the dash style using @edge-stroke; this is simply an alias.
  dash: auto,
  /// Draw a separate stroke for each extrusion offset to
  /// obtain a multi-stroke effect. Offsets may be numbers
  /// (specifying multiples of the stroke's thickness) or lengths.
  ///
  /// #frame-row(..(
  ///     (0,),
  ///     (-1.5,+1.5),
  ///     (-2,0,+2),
  ///     (-.5em,),
  ///     (0, 5pt),
  ///   ).map(e => {
  ///   diagram(edge(
  ///     (0, 0), (1, 0), [#e], "|->",
  ///     extrude: e, stroke: 1pt, label-sep: 1em
  ///   ))
  /// }))
  ///
  /// Some line styles can also be used as a shortcut:
  /// - `edge("=")` produces #fletcher.parsing.LINE_ALIASES.at("=")
  /// - `edge("==")` produces #fletcher.parsing.LINE_ALIASES.at("==")
  ///
  /// See also @edge-shift.
  /// -> number | length | array
  extrude: auto,
  /// Distance to shift the edge perpendicularly.
  ///
  /// #example(```typ
  /// #diagram(
  ///  edge-stroke: 1pt,
  ///  node((0, 0), $A$),
  ///  edge("->", shift: +4pt),
  ///  edge("<-", shift: -4pt),
  ///  node((1, 0), $B$),
  /// )
  /// ```)
  ///
  /// This offsets the edge similarly to @edge-extrude, but also affects marks and labels.
  /// Numbers are multiples of the stroke thickness.
  ///
  /// A pair `(start, end)` shifts the two ends of the edge independently, perpendicular to the
  /// edge at each end. This is useful for fanning several edges into or out of one node, and a
  /// single shift is the same as a pair of equal values. On an edge with corners, the first leg
  /// shifts by `start` and the last leg by `end`, and any legs between stay in place.
  ///
  /// #example(```typ
  /// #diagram(
  ///  edge-stroke: 1pt,
  ///  node((0, 0), [Source], name: <s>),
  ///  node((2, 0), [Sink], name: <t>),
  ///  edge(<s>, <t>, "->", shift: (0pt, +6pt)),
  ///  edge(<s>, <t>, "->", shift: (0pt, -6pt)),
  ///  edge(<s>, "d,rr", <t>, "->", shift: (6pt, 0pt)),
  /// )
  /// ```)
  ///
  /// The ends move before the edge snaps to nodes, so the shifted ends still meet the node
  /// outlines. Edges with a single vertex, such as loops, and edges wrapping CeTZ objects accept
  /// only a single shift, which offsets the whole path after snapping.
  /// -> length | number | array
  shift: 0,
  /// Radius of curvature for rounded corners.
  ///
  /// For extruded edges, this defines the radius of curvature of
  /// the _innermost_ stroke as you go around the bend.
  /// Note that `none`, which enables miter joins, is different from `0`.
  ///
  /// #frame-row(..(none, 0pt, 5pt).map(it => {
  ///   	diagram(
  ///   		edge-stroke: 1pt,
  ///   		edge("r,t,rd,r", "=>", raw(repr(it)), label-pos: 60%, corner-radius: it)
  ///   	)
  ///   }))
  ///
  /// This length specifies the corner radius for right-angled bends.
  /// The actual radius is smaller for acute angles and larger for obtuse angles to balance things visually.
  /// See @path-effect-corner-radius for details.
  /// -> length | number | none
  corner-radius: auto,
  /// Marks or arrows to draw along the edge.
  ///
  /// This can be a _mark shorthand_ like `"->"`, `"<|.."` or `"-x-"`, or an array of _mark objects_ like `(none, ">")` or `((pos: 0.7, inherit: "stealth"),)`.
  ///
  /// Mark shorthands are strings of the form $A_1 L A_2 L dots.c L A_n$, where each $A_i$ is a mark name and
  /// $L in \{#fletcher.parsing.LINE_ALIASES.keys().map(repr).map(raw).map(math.op).join($, $)}$
  /// is a line style (which must be the same for the whole edge).
  /// See the @all-marks for all possible marks and line styles.
  ///
  /// For more control, an array of mark shorthands or @mark-objects[mark objects] may be given.
  ///
  /// #example(```typ
  /// #diagram(edge(marks: (none, ">"))) \
  /// #diagram(edge(marks: (none, (inherit: ">", size: 20)))) \
  /// #diagram(edge(marks: ((inherit: ">", pos: 0.7, stroke: 1pt + blue),)))
  /// ```)
  ///
  /// -> str | array
  marks: (),
  /// Mark size multiplier.
  ///
  /// The `size` parameter of each mark is multiplied by the mark scale before being drawn.
  ///
  /// This is an edge style that can also be set using `diagram(mark-scale: ..)` or `cetz.draw.set-style(edge: (mark-scale: ..))`.
  ///
  /// -> number | percent | auto
  mark-scale: auto,
  /// Content to place along the edge.
  ///
  /// ```example
  /// #diagram(edge("->", $f$))
  /// ```
  ///
  /// The label body may also be given as a positional argument.
  /// ```typc
  /// edge(.., [Label])
  /// edge(.., label: [Label])
  /// ```
  /// Label options can be specified with a dictionary,
  /// or as named arguments by adding `label-` as a prefix .
  /// For example, the following are the same:
  /// ```typc
  /// edge(.., label: (body: [Label], pos: 25%))
  /// edge(.., [Label], label-pos: 25%)
  /// ```
  /// Possible label options are:
  /// - `body`: the content to draw
  /// - `angle`: orientation of the label body (see @edge-label-angle)
  /// - `pos`: the label's position along the edge path (see @edge-label-pos)
  /// - `sep`: padding between the label's body and the path (see @edge-label-sep)
  /// - `side`: which side of the edge to place the body (see @edge-label-side)
  /// - `anchor`: the CeTZ anchor to use for label body (see @edge-label-anchor)
  ///
  /// Multiple labels can be specified with an array:
  /// ```typc
  /// edge(.., label: ([First label], (body: [Second label], pos: 25%)))
  /// ```
  ///
  /// -> content | dictionary | array
  label: none,
  /// Position along the edge path to place labels.
  ///
  /// #frame-row(..(0%, 25%, 50%, 75%, 100%).map(p => fletcher.diagram(
  ///   spacing: 2cm,
  ///   edge((0,0), (1,0), [#p], "->", label-pos: p))
  /// ))
  ///
  /// This can be a `ratio`, relative to the total path length,
  /// or a `float` whose integer part refers to the segment number and
  /// whose fractional part interpolates along the segment (see @path-anchors).
  ///
  /// ```example
  /// #diagram({
  ///   edge((0,0), (1,1), (2,1), (2,0), "->", label: (
  ///     (body: [1st], pos: 0.5),
  ///     (body: [2nd], pos: 1.5),
  ///     (body: [3rd], pos: 2.5, side: right),
  ///   ))
  /// })
  /// ```
  ///
  /// This can be given as an _edge argument_ like `edge(.., $f$, label-pos: 50%)` or as a @edge-label option like `edge(.., label: (body: $f$, pos: 50%))`.
  ///
  /// -> ratio | number | length
  label-pos: auto,
  /// Which side of the edge to place the label on.
  ///
  /// If `auto`, the label is placed roughly above straight edges, or on the outside of curved edges.
  ///
  /// An alignment (e.g., `top`, `left`, `top + left`) means place the label beside the edge to whichever side is nearer that direction.
  /// If given as an alignment, the side may flip depending on the edge's angle.
  ///
  /// If `true`, the label is placed above the edge assuming it goes left to right;
  /// `false` is the opposite side.
  /// In these cases, the side never flips depending on the edge's angle.
  ///
  /// If `center`, the label is placed directly over the edge, and the label fill defaults to white.
  ///
  /// The special alignment values `start` and `end` place the label before or after a point, traveling along the edge. This works best when used like `(pos: 0%, side: start)` or `(pos: 100%, side: end)`.
  /// ```example
  /// #diagram(edge((0,0), "->", (1,1), label: (
  ///   (body: `start`,  side: start,  pos: 0%),
  ///   (body: `left`,   side: left,   pos: 0%),
  ///   (body: `right`,  side: right,  pos: 0%),
  ///   (body: `center`, side: center, pos: 50%),
  ///   (body: `end`,    side: end,    pos: 100%),
  ///   (body: `top`,    side: top,    pos: 100%),
  ///   (body: `bottom`, side: bottom, pos: 100%),
  /// )))
  /// ```
  ///
  /// This can be given as an _edge argument_ like `edge(.., $f$, label-side: top)` or as a @edge-label option like `edge(.., label: (body: $f$, side: top))`.
  ///
  /// -> auto | center | top | bottom | left | right | start | end | bool
  label-side: auto,
  /// Separation between label body and the edge.
  ///
  /// This can be given as an _edge argument_ like `edge(.., $f$, label-sep: 3pt)` or as a @edge-label option like `edge(.., label: (body: $f$, sep: 3pt))`.
  /// -> length
  label-sep: 3pt,
  label-fill: auto,
  /// Angle of the label's body.
  ///
  /// A positive angle goes anticlockwise, with `0deg` being upright.
  ///
  /// An alignment (e.g., `top`, `right`) means to rotate the label with the
  /// edge's direction, such that the label is upright along edges going in
  /// that direction.
  ///
  /// If `auto`, the best of `left` or `right` is chosen; that is,
  /// the label is rotated to be tangent to the edge and roughly the right way up.
  ///
  /// #frame-row(..(0deg, 90deg, auto, right, top, bottom).map(angle => {
  ///   diagram(edge((0,1), (2,0), "->", [#angle], label-angle: angle))
  /// }).map(align.with(bottom)))
  ///
  /// This can be given as an _edge argument_ like `edge(.., $f$, label-angle: auto)` or as a @edge-label option like `edge(.., label: (body: $f$, angle: auto))`.
  ///
  /// -> angle | auto | top | bottom | left | right
  label-angle: 0deg,
  /// The CeTZ anchor to use for the label content.
  ///
  /// If `auto`, the anchor is automatically chosen depending on @edge-label-side and the edge's angle.
  /// This must be `auto` if the `side` option is set.
  ///
  /// -> anchor
  label-anchor: auto,
  /// Names or coordinates of nodes or CeTZ objects to snap the edge's ends to.
  ///
  /// This can be `none` to disable snapping or `auto` to detect nearby nodes.
  /// A pair such as `(none, auto)` can be used to control snapping at each end independently.
  ///
  /// You can use the @debug.edge.snap debug option to see the edge's path before snapping is applied.
  /// Additionally, @debug.edge.snap.from and @debug.edge.snap.to highlight which nodes actually get snapped to.
  ///
  /// -> none | auto | pair
  snap-to: (auto, auto),
  /// When an edge snaps to an object's outline, the edge can be shifted in two ways:
  /// one method is to shorten the edge to the point where it meets
  /// the object (the `"trim"` method); the other method is to move the edge's end vertex to the edge
  /// of the object (the `"move"` method).
  ///
  /// You can pass a pair such as `("trim", "move")` to control the methods for the start and end of the edge independently.
  ///
  /// ```example
  /// #diagram(
  ///   debug: "edge.snap",
  ///   node-fill: yellow,
  ///   node-shape: circle,
  ///   node((0,0), [Snapping]),
  ///   edge("->", `trim`, bend: +90deg, snap-method: "trim"),
  ///   edge("->", `move`, bend: -90deg, snap-method: "move"),
  ///   node((1,0), [Method]),
  /// )
  /// ```
  ///
  /// -> "trim" | "move" | pair
  snap-method: auto,
  /// Gap between the end of the edge and connected nodes.
  ///
  /// Similar to @node-outset, but specific to the edge instead of
  /// the target node.
  /// Can be a single length or a pair of lengths `(from, to)` to control the
  /// outset at either end.
  ///
  /// ```example
  /// #diagram(
  ///   node-fill: teal,
  ///   node((0,0), [A], <a>),
  ///   node((1,0), [B], <b>),
  ///   edge(<a>, "<->", <b>, bend: +60deg, [No outset]),
  ///   edge(<a>, "<->", <b>, bend: -60deg, outset: 5pt, [Outset]),
  /// )
  /// ```
  ///
  /// See also @edge-shorten.
  /// -> length | pair
  outset: auto,
  /// Distance to shorten the edge at either end.
  ///
  /// If a length is given, the edge is shortened at both ends.
  /// A pair of lengths `(start, end)` controls shortening at either end
  /// of the edge independently.
  ///
  /// See also @edge-outset.
  /// -> length | number | array
  shorten: 0,
  /// Name of the edge for use with coordinate anchors.
  ///
  /// Giving a name to an edge allows the use of @path-anchors[path anchors] to connect other edges or CeTZ objects.
  /// -> label | str
  name: none,
  /// Apply CeTZ _path decorations_ do the edge, such as wave or zigzag effects.
  ///
  /// This can be a dictionary containing any of:
  /// - `kind`, one of `"wave"`, `"zigzag"`, `"square"` or `"coil"`
  /// - `wavelength`
  /// - `amplitude`
  /// - `shorten`, distance from ends to start effect from
  /// - `smooth`, distance over which to "ramp" the effect's amplitude for a smoother transition
  ///
  /// The `shorten` and `smooth` options can be lengths, distances (interpreted as multiples of `wavelength`) or a pair of these, controlling the values at the star and end of the path independently.
  ///
  /// ```example
  /// #diagram(
  ///   edge("ru,r", decorate: (kind: "wave", shorten: 5mm, smooth: 0)),
  /// )
  /// ```
  /// ```example
  /// #diagram(edge("rr", decorate: (
  ///   kind: "square",
  ///   amplitude: 3mm,
  ///   shorten: 0,
  ///   smooth: 2mm,
  /// )))
  /// ```
  /// ```example
  /// #diagram(
  ///   edge("ru,r", "~>", decorate: (shorten: (2, 0))),
  /// )
  /// ```
  decorate: auto,
  /// Canvas layer to draw edge on.
  ///
  /// The default is `-1` to be under nodes.
  /// Edges with equal layer are drawn in the order they are inserted.
  ///
  /// #frame-row(..(-1, 0).map(it => {
  ///   diagram({
  ///     node((0,0), $ times $, fill: yellow)
  ///     edge((-1,0), (+1,0), "->", raw("layer: " + repr(it)), layer: it, label-side: start, label-pos: 0%)
  ///   })
  /// }))
  ///
  /// See also @node-layer, which is `1` by default.
  ///
  /// -> number
  layer: auto,

  /// Draw a backdrop under the edge to give the illusion of it crossing over other lines.
  ///
  /// If `true`, draws a backdrop of color @edge-crossing-fill with a thickness @edge-crossing-thickness,
  /// which are both styles that can be set at the diagram level.
  ///
  /// ```example
  /// #diagram(
  ///   edge-stroke: 2pt,
  ///   edge((0,1), (1,0)),
  ///   edge((0,0), (1,1)),
  ///   edge((2,1), (3,0)),
  ///   edge((2,0), (3,1), crossing: true),
  /// )
  /// ```
  ///
  /// To make sure crossing lines are drawn above other lines,
  /// order them later in the diagram or use @edge-layer.
  /// -> bool
  crossing: false,
  /// Color of the "crossing" backdrop  (drawn when @edge-crossing is enabled).
  /// This should match the background of the figure to give the illusion of breaking lines below it.
  ///
  /// #frame-row(..(white, gray, yellow).map(it => {
  ///   diagram(
  ///     edge-crossing-fill: it,
  ///     edge-stroke: 2pt,
  ///     edge((0,1), (1,0)),
  ///     edge((0,0), (1,1), "crossing"),
  ///   )
  /// }))
  /// -> color
  crossing-fill: auto,
  /// Width of the "crossing" backdrop (drawn when @edge-crossing is enabled) as a length or a multiple of the stroke's thickness.
  ///
  /// #frame-row(..(3, 5, 5pt).map(it => {
  ///   diagram(
  ///     edge-crossing-thickness: it,
  ///     edge-stroke: 2pt,
  ///     edge((0,1), (1,0)),
  ///     edge((0,0), (1,1), "crossing"),
  ///     edge((0.5,1), (1,0.5), stroke: 1pt, "crossing"),
  ///     node((0.5, 1.5), raw(repr(it)))
  ///   )
  /// }))
  /// -> number | length
  crossing-thickness: auto,

  /// Whether to return a `metadata` object which can be placed inside equations,
  /// instead of returning an array of functions which can be inserted into a CeTZ canvas.
  ///
  /// If you often use fletcher in math mode, consider defining the shortcut:
  /// ```typ
  /// #let hom = edge.with(in-math: true)
  /// ```
  /// The `hom` edge function can be inserted into equations, like so:
  /// ```typ
  /// #diagram($x hom(|=>) & f(x)$)
  /// ```
  ///
  /// See also @node-in-math.
  /// -> bool
  in-math: false,
  /// Enable debug annotations for only this edge.
  /// See @debug.edge.
  ///
  /// If `auto`, the debug setting is inherited from the enclosing @diagram or @flexigrid.
  debug: auto,
) = {
  let options = (
    vertices: vertices,
    marks: marks,
    mark-scale: mark-scale,
    label: label,
    label-pos: label-pos,
    label-side: label-side,
    label-sep: label-sep,
    label-fill: label-fill,
    label-angle: label-angle,
    label-anchor: label-anchor,
    snap-to: utils.as-pair(snap-to).map(s => if type(s) == std.label { str(s) } else { s }),
    snap-method: snap-method,
    outset: utils.as-pair(outset),
    shorten: utils.as-pair(shorten),
    name: if name != none { str(name) },
    stroke: stroke,
    dash: dash,
    extrude: extrude,
    shift: shift,
    layer: layer,
    crossing: crossing,
    crossing-fill: crossing-fill,
    crossing-thickness: crossing-thickness,
    decorate: decorate,
    shape: (
      kind: auto, // edge kind
      args: (:), // non-vertex arguments specific to edge kind
      draw: none, // accepts (args, vertices) and returns a path
    ),
  )

  options += parsing.interpret-edge-positional-args(args.pos(), options)
  options += interpret-marks-arg(options.marks)

  if options.stroke == none {
    options.stroke = 1pt
    options.extrude = ()
  }
  options.stroke = utils.stroke-to-dict(options.stroke)
  if options.at("dash", default: auto) != auto {
    options.stroke.dash = options.dash
  }

  options.decorate = interpret-decorate-arg(options.decorate)

  let named = args.named()
  let labels = interpret-label-args(options, named)

  options += determine-edge-kind(named, options)

  let args = (
    vertices: options.vertices,
    style: (
      stroke: options.stroke,
      outset: options.outset,
      shorten: options.shorten,
      marks: options.marks,
      extrude: options.extrude,
      shift: options.shift,
      mark-scale: options.mark-scale,
      corner-radius: corner-radius,
      snap-method: options.snap-method,
      decorate: options.decorate,
      crossing-fill: options.crossing-fill,
      crossing-thickness: options.crossing-thickness,
      layer: layer,
    ),
    labels: labels,
    snap-to: options.snap-to,
    name: options.name,
    shape: options.shape,
    crossing: options.crossing,
    debug: debug,
  )

  if in-math {
    args.labels = args.labels.map(label => {
      label.body = math.equation(label.body)
      label
    })
    metadata((fletcher: "edge", args: args))
  } else {
    _edge(..args)
  }
}
