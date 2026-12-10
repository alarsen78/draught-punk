import { useEffect, useRef } from 'react';
import fragmentSource from './shaders/beer.frag.glsl?raw';

const vertexSource = `
attribute vec2 p;
void main() { gl_Position = vec4(p, 0.0, 1.0); }
`;

const FONT = 'bold 14px "Courier New", monospace';

function compile(gl, type, src) {
  const s = gl.createShader(type);
  gl.shaderSource(s, src);
  gl.compileShader(s);
  if (!gl.getShaderParameter(s, gl.COMPILE_STATUS)) {
    throw new Error(gl.getShaderInfoLog(s));
  }
  return s;
}

// Render the scroller text into an offscreen 2D canvas for use as a texture.
function renderText(message) {
  const tc = document.createElement('canvas');
  const ctx = tc.getContext('2d');
  ctx.font = FONT;
  tc.width = Math.max(1, Math.ceil(ctx.measureText(message).width));
  tc.height = 16;
  ctx.font = FONT; // resizing the canvas resets its state
  ctx.fillStyle = '#fff';
  ctx.fillText(message, 0, 13);
  return tc;
}

export default function BeerDemo({ message, virtualHeight = 240, getPulse }) {
  const canvasRef = useRef(null);
  const getPulseRef = useRef(getPulse);
  getPulseRef.current = getPulse;

  useEffect(() => {
    const canvas = canvasRef.current;
    const gl = canvas.getContext('webgl', { antialias: false });
    if (!gl) return;

    const prog = gl.createProgram();
    const vs = compile(gl, gl.VERTEX_SHADER, vertexSource);
    const fs = compile(gl, gl.FRAGMENT_SHADER, fragmentSource);
    gl.attachShader(prog, vs);
    gl.attachShader(prog, fs);
    gl.linkProgram(prog);
    if (!gl.getProgramParameter(prog, gl.LINK_STATUS)) {
      throw new Error(gl.getProgramInfoLog(prog));
    }
    gl.useProgram(prog);

    // Fullscreen triangle
    const buf = gl.createBuffer();
    gl.bindBuffer(gl.ARRAY_BUFFER, buf);
    gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 3, -1, -1, 3]), gl.STATIC_DRAW);
    const loc = gl.getAttribLocation(prog, 'p');
    gl.enableVertexAttribArray(loc);
    gl.vertexAttribPointer(loc, 2, gl.FLOAT, false, 0, 0);

    // Scroller text texture
    const tc = renderText(message);
    const tex = gl.createTexture();
    gl.bindTexture(gl.TEXTURE_2D, tex);
    gl.pixelStorei(gl.UNPACK_FLIP_Y_WEBGL, true);
    gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, tc);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.NEAREST);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.NEAREST);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);

    const uR = gl.getUniformLocation(prog, 'R');
    const uT = gl.getUniformLocation(prog, 'T');
    const uK = gl.getUniformLocation(prog, 'K');
    gl.uniform1i(gl.getUniformLocation(prog, 'TX'), 0);
    gl.uniform2f(gl.getUniformLocation(prog, 'TS'), tc.width, tc.height);

    // Render at a low virtual resolution; CSS scales it up with hard pixels.
    const resize = () => {
      canvas.height = virtualHeight;
      canvas.width = Math.max(1, Math.round((virtualHeight * window.innerWidth) / window.innerHeight));
      gl.viewport(0, 0, canvas.width, canvas.height);
      gl.uniform2f(uR, canvas.width, canvas.height);
    };
    window.addEventListener('resize', resize);
    resize();

    const start = performance.now();
    let raf = 0;
    const frame = (now) => {
      const t = (now - start) / 1000;
      gl.uniform1f(uT, t);
      gl.uniform1f(uK, getPulseRef.current ? getPulseRef.current(t) : 0);
      gl.drawArrays(gl.TRIANGLES, 0, 3);
      raf = requestAnimationFrame(frame);
    };
    raf = requestAnimationFrame(frame);

    return () => {
      cancelAnimationFrame(raf);
      window.removeEventListener('resize', resize);
      gl.deleteTexture(tex);
      gl.deleteBuffer(buf);
      gl.deleteProgram(prog);
      gl.deleteShader(vs);
      gl.deleteShader(fs);
    };
  }, [message, virtualHeight]);

  return <canvas ref={canvasRef} className="beer-demo" />;
}
