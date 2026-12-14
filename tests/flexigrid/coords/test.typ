#set page(width: auto, height: auto, margin: 1em)
#import "/src/exports.typ" as fletcher: diagram, node, edge, cetz


Relative to $x y$ coords

#diagram(
  node-fill: orange.transparentize(50%),
  spacing: 5mm,
  node((10,20), <a>, radius: 5mm),
  node((rel: (5mm, 0)), <b>, radius: 2mm, stroke: 1pt),
  node((rel: (2mm, 0)), radius: 2pt, fill: blue),
  node((rel: (-2mm, 0), to: <b>), radius: 2pt, fill: blue),
  for i in range(4) {
    node((rel: (30deg*i, -5mm), to: <a>), radius: 2mm, stroke: .2pt, fill: none)
  }
)
