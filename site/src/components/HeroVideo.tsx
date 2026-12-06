import { useEffect, useRef, useState } from 'react'
import { useReducedMotion } from '../hooks/useReducedMotion'

/**
 * Hero showcase. AV1 WebM first (1.7 MB), H.264 MP4 fallback (7.9 MB).
 * Plays while on screen and the tab is visible, and resumes when both are true
 * again. A pause button the visitor presses always wins. Reduced-motion
 * visitors start paused.
 */
export function HeroVideo() {
  const ref = useRef<HTMLVideoElement>(null)
  const reduce = useReducedMotion()
  const [playing, setPlaying] = useState(false)
  const userPaused = useRef(false)
  const inView = useRef(false)

  useEffect(() => {
    userPaused.current = reduce
  }, [reduce])

  useEffect(() => {
    const video = ref.current
    if (!video) return

    const tryPlay = () => {
      if (userPaused.current || !inView.current || document.hidden) return
      void video.play().catch(() => {})
    }

    const onPlay = () => setPlaying(true)
    const onPause = () => setPlaying(false)
    video.addEventListener('play', onPlay)
    video.addEventListener('pause', onPause)

    const observer = new IntersectionObserver(
      ([entry]) => {
        inView.current = entry.isIntersecting
        if (entry.isIntersecting) tryPlay()
        else video.pause()
      },
      { threshold: 0.25 },
    )
    observer.observe(video)

    const onVisibility = () => {
      if (document.hidden) video.pause()
      else tryPlay()
    }
    document.addEventListener('visibilitychange', onVisibility)
    window.addEventListener('focus', tryPlay)
    window.addEventListener('pageshow', tryPlay)

    return () => {
      observer.disconnect()
      video.removeEventListener('play', onPlay)
      video.removeEventListener('pause', onPause)
      document.removeEventListener('visibilitychange', onVisibility)
      window.removeEventListener('focus', tryPlay)
      window.removeEventListener('pageshow', tryPlay)
    }
  }, [])

  const toggle = () => {
    const video = ref.current
    if (!video) return
    if (video.paused) {
      userPaused.current = false
      void video.play().catch(() => {})
    } else {
      userPaused.current = true
      video.pause()
    }
  }

  return (
    <>
      <video
        ref={ref}
        className="hero-video"
        muted
        loop
        playsInline
        preload="auto"
        poster="/hero-poster.webp"
        width={1920}
        height={1080}
        disablePictureInPicture
        disableRemotePlayback
        onClick={toggle}
        aria-label="MECUA demo: registering the MCP server, granting permissions, and an agent computing 17 times 23 in Calculator"
      >
        <source src="/hero.webm" type='video/webm; codecs="av01.0.08M.08"' />
        <source src="/hero.mp4" type="video/mp4" />
      </video>
      <button
        type="button"
        className={`video-toggle${playing ? '' : ' is-paused'}`}
        onClick={toggle}
        aria-label={playing ? 'Pause demo' : 'Play demo'}
      >
        {playing ? (
          <svg viewBox="0 0 24 24" aria-hidden="true">
            <rect x="6.5" y="5" width="3.6" height="14" rx="1.2" />
            <rect x="13.9" y="5" width="3.6" height="14" rx="1.2" />
          </svg>
        ) : (
          <svg viewBox="0 0 24 24" aria-hidden="true">
            <path d="M8 5.6v12.8a1 1 0 0 0 1.5.86l10.2-6.4a1 1 0 0 0 0-1.72L9.5 4.74A1 1 0 0 0 8 5.6z" />
          </svg>
        )}
      </button>
    </>
  )
}
