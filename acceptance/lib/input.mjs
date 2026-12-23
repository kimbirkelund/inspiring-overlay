/**
 * Throws unless input may be sent: only to a target that is ready, and with a point, only inside
 * its frame. Whether the target is still frontmost is up to the input helper.
 */
export function requireSafeInput({ isReady, frame, point }) {
  if (!isReady) throw new Error('no input is sent before the target is ready')
  if (!point) return
  const { x, y } = point
  const isInside =
    x >= frame.x && x < frame.x + frame.width && y >= frame.y && y < frame.y + frame.height
  if (!isInside) throw new Error(`(${x}, ${y}) is outside the target ${JSON.stringify(frame)}`)
}
