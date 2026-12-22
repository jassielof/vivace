import Testing
import Vivid

@Test func canvasOverlayClipsAndPreservesTransparentCells() throws {
  var base = Canvas(width: 3, height: 2)
  try base.set(x: 0, y: 0, "a")
  try base.set(x: 1, y: 0, "b")
  var layer = Canvas(width: 3, height: 2)
  try layer.set(x: 0, y: 0, "x")
  try layer.set(x: 2, y: 1, " ")
  base.overlay(layer, x: -1, y: -1)
  #expect(base.render() == "a  \n   ")
  base.overlay(layer, x: 2, y: 1)
  base.overlay(layer, x: .min, y: .max)
  #expect(base.render() == "a  \n  x")
}
