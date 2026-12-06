import { useEffect, useRef, useState } from 'react'

/**
 * Hero showcase. AV1 WebM first (1.7 MB), H.264 MP4 fallback (7.9 MB).
 * Plays only while on screen; reduced-motion visitors get the poster and
 * native controls instead of autoplay.
 */
export function HeroVideo() {
  const ref = useRef<HTMLVideoElement>(null)
  const [reduce, setReduce] = useState(
    () =>
      typeof window !== 'undefined' &&
      window.matchMedia('(prefers-reduced-motion: reduce)').matches,
  )

  useEffect(() => {
    const query = window.matchMedia('(prefers-reduced-motion: reduce)')
    const onChange = () => setReduce(query.matches)
    query.addEventListener('change', onChange)
    return () => query.removeEventListener('change', onChange)
  }, [])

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
      autoPlay={!reduce}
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
