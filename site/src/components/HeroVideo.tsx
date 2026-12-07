import { useEffect, useState } from 'react'

/** Hero showcase video. Poster + webm/mp4 sources live in public/. */
export function HeroVideo() {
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

  return (
    <video
      className="hero-video"
      autoPlay={!reduce}
      muted
      loop
      playsInline
      preload="metadata"
      poster="/hero-poster.webp"
      aria-label="MECUA demo"
    >
      <source src="/hero.webm" type="video/webm" />
      <source src="/hero.mp4" type="video/mp4" />
    </video>
  )
}
