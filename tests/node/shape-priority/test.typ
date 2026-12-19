#import "/src/nodes.typ": resolve-node-shape

#let shape-for(shape, style: (:), defaults: (shape: "ellipse")) = {
  resolve-node-shape(none, defaults, (shape: shape, style: style))
}

// Automatic shapes inherit a compatible default or are inferred from the style.
#assert.eq(shape-for(auto), "ellipse")
#assert.eq(shape-for(auto, defaults: (shape: ellipse)), "ellipse")
#assert.eq(shape-for(auto, style: (radius: 5pt)), "circle")

// Explicit shapes, including aliases, take precedence over the diagram default.
#assert.eq(
  shape-for("house", style: (stroke: 1pt + red, fill: red.lighten(80%), inset: 0.5em)),
  "house",
)
#assert.eq(shape-for(none), "none")
#assert.eq(shape-for(rect), "rect")
