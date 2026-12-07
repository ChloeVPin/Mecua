(function () {
  try {
    if (window.matchMedia('(prefers-reduced-motion: reduce)').matches) return
    document.documentElement.classList.add('js-motion')
    setTimeout(function () {
      if (!document.documentElement.classList.contains('is-loaded')) {
        document.documentElement.classList.remove('js-motion')
      }
    }, 2500)
  } catch (e) {}
})()
