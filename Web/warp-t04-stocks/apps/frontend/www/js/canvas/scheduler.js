const allElements = new Set();
const dirtyElements = new Set();
const animatingElements = new Set();

let rafId = 0;
let frameCount = 0;
let fpsWindowStart = performance.now();
let currentFps = 60;
let onFrameFlush = null;

function tick(now) {
  rafId = 0;
  frameCount += 1;
  const elapsed = now - fpsWindowStart;
  if (elapsed >= 500) {
    currentFps = Math.round((frameCount * 1000) / elapsed);
    frameCount = 0;
    fpsWindowStart = now;
  }

  if (onFrameFlush) {
    onFrameFlush(now, currentFps);
  }

  if (dirtyElements.size > 0) {
    const batch = Array.from(dirtyElements);
    dirtyElements.clear();
    for (let i = 0; i < batch.length; i++) {
      batch[i].renderCanvas(now);
    }
  }

  if (animatingElements.size > 0) {
    const active = Array.from(animatingElements);
    for (let i = 0; i < active.length; i++) {
      const keepGoing = active[i].renderCanvas(now);
      if (!keepGoing) {
        animatingElements.delete(active[i]);
      }
    }
  }

  if (dirtyElements.size > 0 || animatingElements.size > 0) {
    schedule();
  }
}

function schedule() {
  if (!rafId) {
    rafId = requestAnimationFrame(tick);
  }
}

export function setFrameFlushCallback(fn) {
  onFrameFlush = fn;
}

export function registerCanvas(el) {
  allElements.add(el);
  dirtyElements.add(el);
  schedule();
}

export function unregisterCanvas(el) {
  allElements.delete(el);
  dirtyElements.delete(el);
  animatingElements.delete(el);
}

export function markDirty(el) {
  if (!el || !allElements.has(el)) return;
  dirtyElements.add(el);
  schedule();
}

export function markAnimating(el) {
  if (!el || !allElements.has(el)) return;
  animatingElements.add(el);
  schedule();
}

export function markAllDirty() {
  for (const el of allElements) {
    dirtyElements.add(el);
  }
  schedule();
}

export function ensureTick() {
  schedule();
}

export function getFps() {
  return currentFps;
}
