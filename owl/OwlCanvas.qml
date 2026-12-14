// An OWL Canvas: asks the instance for this frame's display list and paints
// it. The drawing calls are evaluated in dp, so the context is scaled once.
//
// A widget that reads `time` repaints every frame while its board is up
// (OwlWidget's frame counter); any other repaints only when the node, the
// size or the theme changes.

import QtQuick
import "OwlLayout.js" as L

Canvas {
  id: root

  property var node: null
  property var widget: null

  readonly property real dp: root.widget ? root.widget.dp : 1
  // Read from the node when asked, not bound: a node a render kept has had its
  // drawing replaced in place (OwlWidget.share), which no binding sees.

  // Fills the space unless sized; OwlLayout.place() gives it that space.
  implicitWidth: 0
  implicitHeight: 0

  // The GPU path: the default Image target rasterises in software, which at
  // 60 frames a second is the whole budget of a phone CPU.
  // Rasterised on a thread of its own, not the GUI thread every touch and every
  // other widget waits on. Qt 6 has no FramebufferObject canvas: it was an Image.
  renderTarget: Canvas.Image
  renderStrategy: Canvas.Threaded

  // Whether the last drawing read `time`; until the first, it may have. Only
  // then does the frame clock repaint this canvas: a gradient beside an
  // animation was rasterised again every frame, for a picture that never moved.
  property bool drawsTime: true
  onDrawsTimeChanged: root.countIn()
  onWidgetChanged: root.countIn()
  Component.onCompleted: root.countIn()
  Component.onDestruction: { root.gone = true; root.countIn() }

  // The widget this canvas is counted in by timeCanvases, or null. Kept, not
  // worked out from what changed: the first drawing can come before
  // onCompleted, and taking out a canvas that was never put in left the
  // widget's count short, its clock stopped with a canvas still reading `time`.
  property var countedIn: null
  property bool gone: false
  function countIn(): void {
    var now = root.drawsTime && !root.gone ? root.widget : null
    var was = root.countedIn
    if (now === was) return
    root.countedIn = now
    if (was) was.timeCanvases -= 1
    if (now) now.timeCanvases += 1
  }

  readonly property var deps: [root.node, root.width, root.height,
    root.widget ? root.widget.renders : 0,
    root.widget ? root.widget.palette : null, root.widget ? root.widget.fontsLoaded : 0,
    root.widget ? root.widget.filesLoaded : 0]
  // At once, not by callLater: a canvas first painted after the Texts around it had Qt lose their emoji.
  // While a render is put on screen it waits for its end, `renders`, so a new node isn't drawn twice.
  onDepsChanged: if (!root.widget || !root.widget.rendering) root.prepare()
  // The frame clock apart from deps: prepare() sets drawsTime, and a binding that read it there was a loop, which
  // Qt leaves as it was, so a canvas that came to read `time` later on stood still.
  Connections {
    target: root.widget
    enabled: root.drawsTime
    function onFrameChanged(): void { root.prepare() }
  }

  // The drawing's calls, worked out when anything it may read changed, and
  // rasterised only when they differ from the last ones. Working them out is a
  // millisecond; rasterising is the expensive half, and a widget that renders
  // every second for a clock it never draws would otherwise pay it every second.
  property var ops: null
  property string opsKey: ""
  // How many drawings in a row differed from the one before. A 3D scene's all do, and writing thousands of
  // triangles out to find that costs a quarter of drawing them: of one that long, after a few, only one in 16
  // is compared. Any other is compared each time, since painting the same picture again costs more.
  property int changes: 0
  property bool lengthy: false
  function prepare(): void {
    if (root.gone) return
    var draw = root.node ? root.node.draw : null
    if (!draw || width <= 0 || height <= 0) {
      if (root.ops !== null) { root.ops = null; root.opsKey = ""; root.requestPaint() }
      return
    }
    // The instance's readsTime is what render() leaves for the tree; borrowed
    // to ask the same question of this drawing, and handed back.
    var inst = root.widget ? root.widget.instance : null
    var was = inst ? inst.readsTime : false
    if (inst) inst.readsTime = false
    var ops = null
    var w = width / root.dp, h = height / root.dp
    // What the drawing reads, so a change to it draws again (OwlWidget.drawReads).
    if (inst) {
      var read = inst.reading(function () { ops = draw(w, h) })
      for (var k = 0; k < read.length; k++) root.widget.drawReads[read[k]] = true
    } else {
      ops = draw(w, h)
    }
    if (inst) {
      root.drawsTime = inst.readsTime
      inst.readsTime = was
    }
    if (++root.changes > 4 && root.lengthy && root.changes % 16 > 1) {
      root.ops = ops
      root.opsKey = ""
      root.requestPaint()
      return
    }
    // Colours and fonts are part of the picture without being in the calls.
    var key = JSON.stringify(ops) + "|" + width + "x" + height + "|"
              + (root.widget ? JSON.stringify(root.widget.palette) + root.widget.fontsLoaded + "|" + root.widget.filesLoaded : "")
    root.lengthy = key.length > 100000
    if (key === root.opsKey) { root.changes = 0; return }
    root.ops = ops
    root.opsKey = key
    root.requestPaint()
  }

  // Images a drawing call names load asynchronously; the frame that asked
  // for one skips it and the next frame, after onImageLoaded, has it.
  // Asked once per painting: an asset's URL is the whole picture as text, and a
  // scene asks for its image again for every triangle it covers.
  property var imagesAsked: new Map()
  readonly property var images: ({
    get: function(src) {
      var got = root.imagesAsked.get(src)
      if (got === undefined) {
        got = root.image(src)
        // Drawn by its URL, an asset has all its text read again each time; as pixels, it's only drawn.
        if (got !== null && got.length > 2000) got = root.context.createImageData(got)
        root.imagesAsked.set(src, got)
      }
      return got
    }
  })
  function image(src) {
    var url = root.widget ? root.widget.localUrl(src) : ""
    if (!url) return null
    if (root.isImageLoaded(url)) return url
    if (!root.isImageLoading(url) && !root.isImageError(url)) root.loadImage(url)
    return null
  }
  onImageLoaded: root.requestPaint()

  onPaint: {
    var ctx = getContext("2d")
    ctx.reset()
    if (!root.ops || width <= 0 || height <= 0) return
    ctx.scale(root.dp, root.dp)
    root.imagesAsked.clear()
    L.paint(ctx, root.ops, {
      foreground: root.widget ? root.widget.ink("foreground") : "white",
      font: function(name) { return root.widget ? root.widget.fontFamily(name) : "sans-serif" }
    },
      root.widget ? root.widget.sansFamily : "sans-serif", root.images)
  }
}
