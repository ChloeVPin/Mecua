import { useEffect, useRef } from 'react'
import { useReducedMotion } from '../hooks/useReducedMotion'

/**
 * Hero showcase. AV1 WebM first (1.7 MB), H.264 MP4 fallback (7.9 MB).
 * Starts when on screen and pauses when not. Reduced-motion visitors get the
 * poster and native controls instead.
 */
export function HeroVideo() {
  const ref = useRef<HTMLVideoElement>(null)
  const reduce = useReducedMotion()

  useEffect(() => {
    const video = ref.current
    if (!video || reduce) return

    const observer = new IntersectionObserver(
      ([entry]) => {
        if (entry.isIntersecting) {
          void video.play().catch(() => {})
        } else {
          video.pause()
        }
      },
      { threshold: 0.25 },
    )
    observer.observe(video)

    const onVisibility = () => {
      if (document.hidden) video.pause()
    }
    document.addEventListener('visibilitychange', onVisibility)

    return () => {
      observer.disconnect()
      document.removeEventListener('visibilitychange', onVisibility)
    }
  }, [reduce])

  return (
    <video
      ref={ref}
      className="hero-video"
      muted
      loop
      playsInline
      controls={reduce}
      preload="auto"
      poster="/hero-poster.webp"
      width={1920}
      height={1080}
      disablePictureInPicture
      disableRemotePlayback
      aria-label="MECUA demo: registering the MCP server, granting permissions, and an agent computing 17 times 23 in Calculator"
    >
      <source src="/hero.webm" type='video/webm; codecs="av01.0.08M.08"' />
      <source src="/hero.mp4" type="video/mp4" />
    </video>
  )
}
