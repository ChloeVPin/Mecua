// Runs before first paint: enables the entrance animation unless motion is reduced.
;(function () {
  try {
    if (window.matchMedia('(prefers-reduced-motion: reduce)').matches) return
    var root = document.documentElement
    root.classList.add('js-motion')
    setTimeout(function () {
      if (!root.classList.contains('is-loaded')) root.classList.remove('js-motion')
    }, 2500)
  } catch {}
})()
