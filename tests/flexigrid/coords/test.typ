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

#pagebreak()

Relative to $u v$ coords

#diagram(
  node-fill: orange,
  spacing: 5mm,
  node((10,20), <a>, radius: 5mm),
  node((12,22), <b>, radius: 2mm),
  edge((rel: (0,1), to: <a>), "r,uu,l", "->", shorten: 1pt),
  edge((rel: (0,-1), to: <a>), "l,dd,r", "->", shorten: 1pt),
  edge((rel: (1,0), to: <b>), "u,ll,d", "->", shorten: 1pt),
  edge((rel: (-1,0), to: <b>), "d,rr,u", "->", shorten: 1pt),
)
