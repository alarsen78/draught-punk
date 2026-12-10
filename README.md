# DRAUGHT PUNK

A retro demoscene-style intro: a pint of beer rendered in a single fragment shader at 240 scanlines, with a text scroller and a procedural chiptune/darksynth soundtrack that drives the visuals.

## Tech stack

- **React 19** – app shell and UI
- **Vite** – dev server and build
- **WebGL** – all visuals, drawn by one GLSL fragment shader
- **Web Audio API** – music, synthesized at runtime (no samples)

## Architecture

- `src/App.jsx` – top-level component; owns the scroller message, music toggle, and passes the kick-drum pulse to the renderer.
- `src/BeerDemo.jsx` – sets up the WebGL canvas, renders the scroller text into a texture, and runs the animation loop.
- `src/shaders/beer.frag.glsl` – the entire scene, drawn procedurally per pixel.
- `src/music.js` – a small step sequencer and synth that plays the soundtrack and exposes a beat pulse for syncing the visuals.

## Running

```sh
npm install
npm run dev       # local dev server
npm run dev:lan   # expose on the local network
npm run build     # production build in dist/
```

Click or press **M** / **Space** to toggle the music.

## Links

https://draught-punk.vercel.app/
https://github.com/alarsen78/draught-punk
