import { useEffect, useRef } from 'react'
import { drawDom } from './liquid-glass/dom-snapshot'

const MOBILE = '(hover: none) and (pointer: coarse), (max-width: 760px)'

const VERT = `#version 300 es
in vec2 p;
void main() { gl_Position = vec4(p, 0.0, 1.0); }
`

// Prism-edge-slider rim math, applied to the page behind the viewport edges.
const FRAG = `#version 300 es
precision highp float;
uniform vec2 uRes;
uniform vec2 uPage;
uniform float uScroll;
uniform float uDpr;
uniform float uGlass;
uniform float uReach;
uniform float uPrism;
uniform sampler2D uTex;
uniform sampler2D uVideo;
uniform float uVideoOn;
uniform vec4 uVideoRect;
uniform vec2 uVideoScale;
uniform float uVideoRadius;
out vec4 outColor;

vec3 spectrum(float t) {
  return max(vec3(
    1.0 - abs(t - 1.0) * 1.9,
    1.0 - abs(t - 0.5) * 2.4,
    1.0 - abs(t) * 1.9
  ), 0.0) + 0.02;
}

vec3 hueRotate(vec3 c, float a) {
  const vec3 k = vec3(0.57735027);
  float ca = cos(a);
  return c * ca + cross(k, c) * sin(a) + k * dot(k, c) * (1.0 - ca);
}

vec3 hazeTint(vec3 c) {
  vec3 ghost = hueRotate(c, -1.22);
  float luma = dot(ghost, vec3(0.299, 0.587, 0.114));
  return clamp(mix(vec3(luma), ghost, 1.8), 0.0, 1.0);
}

vec2 glassAt(vec2 fc) {
  float H = uRes.y;
  float cx = uRes.x * 0.5;
  float r = 161.5 * uDpr;
  float dt = fc.y;
  float db = H - fc.y;
  float xn = clamp((fc.x - cx) / (r * 1.3), -1.0, 1.0);
  float bow = 1.0 + 0.04 * (1.0 - xn * xn);
  float A = 165.0 * uDpr * uGlass * bow;
  float L = max(57.0 * uDpr * uReach, 1e-3);
  float MU = max(68.0 * uDpr * uReach, 1e-3);
  float sy = fc.y + A * (exp(-dt / L) - exp(-db / L));
  float m = 1.0 + 0.31 * uGlass * (exp(-dt / MU) + exp(-db / MU));
  return vec2(cx + (fc.x - cx) / m, sy);
}

vec3 pageAt(vec2 p) {
  vec2 page = vec2(p.x / uDpr, p.y / uDpr + uScroll);
  if (uVideoOn > 0.5) {
    vec2 half_ = uVideoRect.zw * 0.5;
    vec2 local = page - uVideoRect.xy - half_;
    vec2 d = abs(local) - (half_ - uVideoRadius);
    float sd = length(max(d, 0.0)) + min(max(d.x, d.y), 0.0) - uVideoRadius;
    if (sd < 0.0) {
      vec2 q = local / uVideoRect.zw * uVideoScale + 0.5;
      return texture(uVideo, q).rgb;
    }
  }
  vec2 uv = page / uPage;
  if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0) {
    return vec3(0.973, 0.965, 0.957);
  }
  return texture(uTex, uv).rgb;
}

void main() {
  vec2 fc = vec2(gl_FragCoord.x, uRes.y - gl_FragCoord.y);
  float edge = min(fc.y, uRes.y - fc.y);
  float reach = (64.0 + 16.0 * uPrism) * uDpr;
  float f = clamp(1.0 - edge / reach, 0.0, 1.0);
  if (f <= 0.0) { outColor = vec4(0.0); return; }

  // The bend eases in from zero, so the rim meets the page with no seam.
  float ease = smoothstep(0.0, 1.0, f);
  vec2 s = mix(fc, glassAt(fc), ease);
  vec3 col = pageAt(s);
  float kk = uPrism * f * f;
  vec2 dir = normalize(vec2((fc.x - uRes.x * 0.5) * 0.45, fc.y - uRes.y * 0.5) + 1e-4);
  float off = 30.0 * uDpr * kk;
  vec3 acc = vec3(0.0);
  vec3 wsum = vec3(0.0);

  for (int i = 0; i < 7; i++) {
    float t = float(i) / 6.0;
    vec3 w = spectrum(t);
    acc += pageAt(s - dir * off * t) * w;
    wsum += w;
  }

  col = acc / wsum;
  vec3 ghost = hazeTint(pageAt(s - dir * 90.0 * uDpr * kk));
  col = mix(col, ghost, 0.28 * kk);
  col = mix(col, vec3(1.0), 0.09 * f);
  // Opaque toward the edge: one refracted image, never a double.
  outColor = vec4(col, smoothstep(0.0, 0.35, f));
}
`

function compile(gl: WebGL2RenderingContext, type: number, source: string) {
  const shader = gl.createShader(type)
  if (!shader) return null
  gl.shaderSource(shader, source)
  gl.compileShader(shader)
  if (!gl.getShaderParameter(shader, gl.COMPILE_STATUS)) {
    gl.deleteShader(shader)
    return null
  }
  return shader
}

/** Live prismatic glass rim at the top and bottom of the viewport. */
export function PrismEdge() {
  const canvasRef = useRef<HTMLCanvasElement>(null)

  useEffect(() => {
    const canvas = canvasRef.current
    if (!canvas) return
    // Phones get solid safe-area edges instead (see .safe-edge); Safari's own
    // bars sit over the viewport edges there.
    if (window.matchMedia(MOBILE).matches) return
    const gl = canvas.getContext('webgl2', {
      alpha: true,
      premultipliedAlpha: false,
      antialias: false,
    })
    if (!gl) return

    const vs = compile(gl, gl.VERTEX_SHADER, VERT)
    const fs = compile(gl, gl.FRAGMENT_SHADER, FRAG)
    if (!vs || !fs) return
    const program = gl.createProgram()
    if (!program) return
    gl.attachShader(program, vs)
    gl.attachShader(program, fs)
    gl.linkProgram(program)
    if (!gl.getProgramParameter(program, gl.LINK_STATUS)) return
    gl.useProgram(program)

    const buffer = gl.createBuffer()
    gl.bindBuffer(gl.ARRAY_BUFFER, buffer)
    gl.bufferData(
      gl.ARRAY_BUFFER,
      new Float32Array([-1, -1, 3, -1, -1, 3]),
      gl.STATIC_DRAW,
    )
    const position = gl.getAttribLocation(program, 'p')
    gl.enableVertexAttribArray(position)
    gl.vertexAttribPointer(position, 2, gl.FLOAT, false, 0, 0)

    const u = {
      res: gl.getUniformLocation(program, 'uRes'),
      page: gl.getUniformLocation(program, 'uPage'),
      scroll: gl.getUniformLocation(program, 'uScroll'),
      dpr: gl.getUniformLocation(program, 'uDpr'),
      glass: gl.getUniformLocation(program, 'uGlass'),
      reach: gl.getUniformLocation(program, 'uReach'),
      prism: gl.getUniformLocation(program, 'uPrism'),
      tex: gl.getUniformLocation(program, 'uTex'),
      video: gl.getUniformLocation(program, 'uVideo'),
      videoOn: gl.getUniformLocation(program, 'uVideoOn'),
      videoRect: gl.getUniformLocation(program, 'uVideoRect'),
      videoScale: gl.getUniformLocation(program, 'uVideoScale'),
      videoRadius: gl.getUniformLocation(program, 'uVideoRadius'),
    }

    const texture = gl.createTexture()
    gl.activeTexture(gl.TEXTURE0)
    gl.bindTexture(gl.TEXTURE_2D, texture)
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR)
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR)
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE)
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE)
    gl.uniform1i(u.tex, 0)

    // Live video frames (or the poster until the video can play).
    const videoTex = gl.createTexture()
    gl.activeTexture(gl.TEXTURE1)
    gl.bindTexture(gl.TEXTURE_2D, videoTex)
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR)
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR)
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE)
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE)
    gl.texImage2D(
      gl.TEXTURE_2D,
      0,
      gl.RGBA,
      1,
      1,
      0,
      gl.RGBA,
      gl.UNSIGNED_BYTE,
      new Uint8Array([0, 0, 0, 255]),
    )
    gl.uniform1i(u.video, 1)
    gl.activeTexture(gl.TEXTURE0)

    const snapshot = document.createElement('canvas')
    const ctx = snapshot.getContext('2d')
    let pageHeight = 1
    let disposed = false
    let raf = 0
    let loop = 0
    let captureTimer = 0
    let videoSource: TexImageSource | null = null
    let sourceW = 16
    let sourceH = 9

    const poster = new Image()
    poster.onload = () => {
      if (disposed || videoSource) return
      videoSource = poster
      sourceW = poster.naturalWidth || 16
      sourceH = poster.naturalHeight || 9
      uploadVideo()
      draw()
    }
    poster.src = '/hero-poster.webp'

    const stageEl = () =>
      document.querySelector<HTMLElement>('.video-stage')
    const videoEl = () =>
      document.querySelector<HTMLVideoElement>('.video-stage video')

    const uploadVideo = () => {
      const video = videoEl()
      if (video && video.readyState >= 2 && video.videoWidth > 0) {
        videoSource = video
        sourceW = video.videoWidth
        sourceH = video.videoHeight
      }
      if (!videoSource) return
      gl.activeTexture(gl.TEXTURE1)
      gl.bindTexture(gl.TEXTURE_2D, videoTex)
      gl.pixelStorei(gl.UNPACK_FLIP_Y_WEBGL, false)
      try {
        gl.texImage2D(
          gl.TEXTURE_2D,
          0,
          gl.RGBA,
          gl.RGBA,
          gl.UNSIGNED_BYTE,
          videoSource,
        )
      } catch {
        /* a frame that cannot be read is skipped */
      }
      gl.activeTexture(gl.TEXTURE0)
    }

    const reachCss = () => 64 + 16 * 0.25 + 48

    /** Updates the video rect uniforms; returns whether the rim can see it. */
    const placeVideo = () => {
      const stage = stageEl()
      if (!stage || !videoSource) {
        gl.uniform1f(u.videoOn, 0)
        return false
      }
      const rect = stage.getBoundingClientRect()
      const visible = Number(getComputedStyle(stage).opacity) > 0.5
      if (!visible || rect.width < 2 || rect.height < 2) {
        gl.uniform1f(u.videoOn, 0)
        return false
      }
      const y = window.scrollY
      gl.uniform1f(u.videoOn, 1)
      gl.uniform4f(u.videoRect, rect.left, rect.top + y, rect.width, rect.height)
      gl.uniform1f(
        u.videoRadius,
        parseFloat(getComputedStyle(stage).borderTopLeftRadius) || 0,
      )
      // object-fit: cover
      const box = rect.width / rect.height
      const src = sourceW / sourceH
      gl.uniform2f(
        u.videoScale,
        box > src ? 1 : box / src,
        box > src ? src / box : 1,
      )
      const reach = reachCss()
      const vh = window.innerHeight
      return (
        (rect.top < reach && rect.bottom > 0) ||
        (rect.bottom > vh - reach && rect.top < vh)
      )
    }

    const render = () => {
      gl.useProgram(program)
      gl.viewport(0, 0, canvas.width, canvas.height)
      gl.uniform1f(u.scroll, window.scrollY)
      gl.clearColor(0, 0, 0, 0)
      gl.clear(gl.COLOR_BUFFER_BIT)
      gl.drawArrays(gl.TRIANGLES, 0, 3)
    }

    const tick = () => {
      loop = 0
      if (disposed) return
      gl.useProgram(program)
      const sees = placeVideo()
      const video = videoEl()
      if (sees) uploadVideo()
      render()
      if (sees && video && !video.paused) loop = requestAnimationFrame(tick)
    }

    const draw = () => {
      if (loop) return
      tick()
    }

    const capture = () => {
      if (disposed || !ctx) return
      const w = document.documentElement.clientWidth
      const y = window.scrollY
      pageHeight = Math.max(
        window.innerHeight,
        document.documentElement.scrollHeight,
      )
      const maxTexture = gl.getParameter(gl.MAX_TEXTURE_SIZE) as number
      const scale = Math.min(1, maxTexture / pageHeight)
      snapshot.width = Math.max(1, Math.round(w * scale))
      snapshot.height = Math.max(1, Math.round(pageHeight * scale))
      ctx.setTransform(scale, 0, 0, scale, 0, 0)
      ctx.clearRect(0, 0, w, pageHeight)
      ctx.fillStyle = '#f8f6f6'
      ctx.fillRect(0, 0, w, pageHeight)

      try {
        drawDom(ctx, document.body, {
          // Rects are viewport-relative: the page top sits at -scrollY.
          origin: { left: 0, top: -y },
          region: { left: 0, top: -y, right: w, bottom: pageHeight - y },
          onStale: () => scheduleCapture(),
          skip: (element) =>
            element === canvas ||
            element.tagName === 'CANVAS' ||
            element.hasAttribute('data-prism-edge') ||
            element.closest('.video-stage') !== null,
        })
      } catch {
        /* keep the paper fill */
      }

      gl.bindTexture(gl.TEXTURE_2D, texture)
      gl.pixelStorei(gl.UNPACK_FLIP_Y_WEBGL, false)
      gl.texImage2D(
        gl.TEXTURE_2D,
        0,
        gl.RGBA,
        gl.RGBA,
        gl.UNSIGNED_BYTE,
        snapshot,
      )
      gl.uniform2f(u.page, w, pageHeight)
      draw()
    }

    // A request never pulls a pending capture earlier: a short wait (fonts,
    // layout) must not cut in ahead of the entrance animations settling.
    let captureAt = 0
    const scheduleCapture = (delay = 250) => {
      const at = performance.now() + delay
      if (captureTimer && at <= captureAt) return
      window.clearTimeout(captureTimer)
      captureAt = at
      captureTimer = window.setTimeout(() => {
        captureTimer = 0
        if (!disposed) capture()
      }, delay)
    }

    const resize = () => {
      const w = document.documentElement.clientWidth
      const h = window.innerHeight
      const dpr = Math.min(2, window.devicePixelRatio || 1)
      canvas.width = Math.max(1, Math.round(w * dpr))
      canvas.height = Math.max(1, Math.round(h * dpr))
      canvas.style.width = `${w}px`
      canvas.style.height = `${h}px`
      gl.useProgram(program)
      gl.uniform2f(u.res, canvas.width, canvas.height)
      gl.uniform1f(u.dpr, dpr)
      // Strength is in pixels; ease it on small screens so the rim stays subtle.
      const small = w < 760
      gl.uniform1f(u.glass, small ? 0.07 : 0.14)
      gl.uniform1f(u.reach, small ? 0.75 : 1)
      gl.uniform1f(u.prism, small ? 0.14 : 0.25)
      capture()
    }

    const onScroll = () => {
      if (raf) return
      raf = requestAnimationFrame(() => {
        raf = 0
        draw()
      })
    }
    const onResize = () => {
      cancelAnimationFrame(raf)
      raf = 0
      resize()
    }

    resize()
    window.addEventListener('scroll', onScroll, { passive: true })
    window.addEventListener('resize', onResize)
    void document.fonts?.ready.then(() => scheduleCapture(0))
    const onLoad = () => scheduleCapture(0)
    window.addEventListener('load', onLoad)

    // Entrance animations hide elements at first paint: retake once they settle.
    const classes = new MutationObserver(() => scheduleCapture(1100))
    classes.observe(document.documentElement, {
      attributes: true,
      attributeFilter: ['class'],
    })
    const layout = new ResizeObserver(() => scheduleCapture(300))
    layout.observe(document.body)
    scheduleCapture(1400)

    // Retake when a hero entrance transition finishes, and once more when all is calm.
    const onTransitionEnd = (event: TransitionEvent) => {
      const target = event.target as Element | null
      if (target?.closest?.('.hero, .icon-band')) scheduleCapture(120)
    }
    document.addEventListener('transitionend', onTransitionEnd)
    const settled = window.setTimeout(() => scheduleCapture(0), 2600)

    // Keep the rim live while the video plays under it.
    const onPlay = () => draw()
    const attachVideo = () => {
      const video = videoEl()
      if (!video) return null
      video.addEventListener('play', onPlay)
      video.addEventListener('loadeddata', onPlay)
      video.addEventListener('seeked', onPlay)
      return video
    }
    const video = attachVideo()

    return () => {
      disposed = true
      cancelAnimationFrame(raf)
      cancelAnimationFrame(loop)
      window.clearTimeout(captureTimer)
      window.clearTimeout(settled)
      document.removeEventListener('transitionend', onTransitionEnd)
      classes.disconnect()
      layout.disconnect()
      window.removeEventListener('scroll', onScroll)
      window.removeEventListener('resize', onResize)
      window.removeEventListener('load', onLoad)
      video?.removeEventListener('play', onPlay)
      video?.removeEventListener('loadeddata', onPlay)
      video?.removeEventListener('seeked', onPlay)
      gl.deleteTexture(videoTex)
      gl.deleteTexture(texture)
      gl.deleteBuffer(buffer)
      gl.deleteProgram(program)
      gl.deleteShader(vs)
      gl.deleteShader(fs)
    }
  }, [])

  return (
    <>
      <canvas
        ref={canvasRef}
        className="prism-edge-canvas"
        data-prism-edge=""
        aria-hidden="true"
      />
      <div className="safe-edge safe-edge--top" aria-hidden="true" />
      <div className="safe-edge safe-edge--bottom" aria-hidden="true" />
    </>
  )
}
