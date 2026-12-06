import {
  motion,
  useMotionValue,
  useReducedMotion,
  useSpring,
  useTransform,
} from 'motion/react'
import { useEffect } from 'react'

/**
 * The hero mark, alive: pointer position is fed through springs, so the tile
 * tilts and drifts toward the cursor with a little physical lag.
 */
export function LiveLogo() {
  const reduce = useReducedMotion()
  const nx = useMotionValue(0)
  const ny = useMotionValue(0)

  useEffect(() => {
    if (reduce) return
    if (!window.matchMedia('(hover: hover) and (pointer: fine)').matches) return

    let frame = 0

    const onMove = (event: PointerEvent) => {
      cancelAnimationFrame(frame)
      frame = requestAnimationFrame(() => {
        nx.set((event.clientX / window.innerWidth - 0.5) * 2)
        ny.set((event.clientY / window.innerHeight - 0.5) * 2)
      })
    }

    window.addEventListener('pointermove', onMove, { passive: true })
    return () => {
      cancelAnimationFrame(frame)
      window.removeEventListener('pointermove', onMove)
    }
  }, [nx, ny, reduce])

  const rotateXSource = useTransform(ny, (value) => value * -8)
  const rotateYSource = useTransform(nx, (value) => value * 12)
  const xSource = useTransform(nx, (value) => value * 10)
  const ySource = useTransform(ny, (value) => value * 8)

  const rotateX = useSpring(rotateXSource, {
    stiffness: 150,
    damping: 20,
    mass: 0.4,
  })
  const rotateY = useSpring(rotateYSource, {
    stiffness: 150,
    damping: 20,
    mass: 0.4,
  })
  const x = useSpring(xSource, { stiffness: 120, damping: 22, mass: 0.5 })
  const y = useSpring(ySource, { stiffness: 120, damping: 22, mass: 0.5 })

  return (
    <motion.div
      className="app-icon-live"
      style={{
        rotateX,
        rotateY,
        x,
        y,
        transformPerspective: 800,
      }}
      whileHover={reduce ? undefined : { scale: 1.035 }}
      transition={{ type: 'spring', stiffness: 200, damping: 18 }}
    >
      <div className="app-icon-tile">
        <img
          src="/icons/logo-256.png"
          alt="MECUA app icon"
          draggable={false}
        />
      </div>
    </motion.div>
  )
}
