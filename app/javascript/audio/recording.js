const MIME_CANDIDATES = ["audio/webm;codecs=opus", "audio/webm", "audio/mp4", "audio/ogg;codecs=opus"]

export function recordingExtension(mimeType) {
  if (mimeType.includes("mp4")) return "m4a"
  if (mimeType.includes("ogg")) return "ogg"
  return "webm"
}

export class AudioRecording {
  static supported() {
    return typeof MediaRecorder !== "undefined" && !!navigator.mediaDevices?.getUserMedia
  }

  async start({ onStop, onError, maxMs }) {
    const session = { chunks: [] }
    this.session = session
    try {
      const stream = await navigator.mediaDevices.getUserMedia({ audio: true })
      session.stream = stream
      if (this.session !== session) {
        this.release(session)
        return false
      }

      const mimeType = MIME_CANDIDATES.find((type) => MediaRecorder.isTypeSupported(type))
      const recorder = mimeType ? new MediaRecorder(stream, { mimeType }) : new MediaRecorder(stream)
      session.recorder = recorder
      recorder.addEventListener("dataavailable", ({ data }) => {
        if (this.session === session && data.size > 0) session.chunks.push(data)
      })
      recorder.addEventListener("error", () => {
        if (this.session !== session) return
        this.cancel()
        onError()
      })
      recorder.addEventListener("stop", () => {
        if (this.session !== session) return

        const durationMs = Math.min(session.durationMs ?? this.elapsedMs(), maxMs ?? Infinity)
        const type = recorder.mimeType || session.chunks[0]?.type || "audio/webm"
        const blob = new Blob(session.chunks, { type })
        this.cancel()
        onStop({ blob, mimeType: type, durationMs })
      })

      session.startedAt = performance.now()
      // One blob when the technician stops. A timeslice makes desktop Safari
      // (audio/mp4) end the take at the first slice.
      recorder.start()
      if (maxMs) session.timer = setTimeout(() => this.stop(), maxMs)
      return true
    } catch (error) {
      if (this.session !== session) return false
      this.cancel()
      throw error
    }
  }

  elapsedMs() {
    return this.session?.startedAt == null ? 0 : Math.round(performance.now() - this.session.startedAt)
  }

  stop() {
    const session = this.session
    if (session?.recorder?.state !== "recording") return

    session.durationMs = this.elapsedMs()
    clearTimeout(session.timer)
    session.recorder.stop()
  }

  cancel() {
    const session = this.session
    if (!session) return

    this.session = null
    clearTimeout(session.timer)
    if (session.recorder?.state === "recording") session.recorder.stop()
    this.release(session)
  }

  release(session) {
    session.stream?.getTracks().forEach((track) => track.stop())
  }
}
