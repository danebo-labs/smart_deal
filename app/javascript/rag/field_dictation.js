import { AudioRecording, recordingExtension } from "audio/recording"

const MIN_MS = 800
const MAX_MS = 45_000
const REQUEST_TIMEOUT_MS = 25_000
const TECHNICAL_TEXT = /(?<![\p{L}\p{N}])(?:[+-]?\d+(?:[.,]\d+)?\s*(?:Vcc|Vca|mV|V|mA|A|kΩ|Ω|Hz|mm|cm|m\/s|°C|%)|(?=[A-Z0-9/-]*\d)[A-Z][A-Z0-9]*(?:[-/][A-Z0-9]+)*\+?|0\d+)(?![\p{L}\p{N}])/gu

export class FieldDictation {
  constructor({ input, button, readButton, status, highlights, url, onDraft, onSpeak }) {
    Object.assign(this, { input, button, readButton, status, highlights, url, onDraft, onSpeak })
    this.recording = new AudioRecording()
    this.setState("idle")
  }

  setState(state, message = "") {
    this.state = state
    this.button.dataset.state = state
    const label = {
      starting: "Abriendo micrófono…",
      recording: "Detener dictado",
      retry: "Reintentar dictado",
      transcribing: "Transcribiendo…"
    }[state] || "Dictar"
    this.button.setAttribute("aria-label", label)
    this.button.setAttribute("aria-pressed", state === "recording" ? "true" : "false")
    const name = this.button.querySelector("[data-voice-name]")
    if (name) name.textContent = label
    else this.button.textContent = label
    const recording = state === "recording"
    this.button.querySelector("[data-voice-icon='mic']")?.toggleAttribute("hidden", recording)
    this.button.querySelector("[data-voice-icon='stop']")?.toggleAttribute("hidden", !recording)
    this.setDisabled(this.disabled)
    this.status.textContent = message
    if (state === "recording") this.startClock()
    else this.stopClock()
    this.updateDraft()
  }

  setDisabled(disabled) {
    this.disabled = disabled
    this.button.disabled = Boolean(disabled) || this.state === "transcribing"
    this.readButton.disabled = disabled || this.state !== "idle"
  }

  async toggle(caseId) {
    if (this.state === "recording") {
      if (Date.now() - this.startedAt < MIN_MS) return
      return this.recording.stop()
    }
    if (this.state === "retry") return this.transcribe(true)
    if (this.state !== "idle" || this.disabled) return

    if (!AudioRecording.supported()) {
      this.setState("idle", "Micrófono no disponible. Puedes escribir.")
      return
    }

    this.setState("starting")
    this.originalDraft = this.input.value
    try {
      const started = await this.recording.start({
        maxMs: MAX_MS,
        onStop: (clip) => {
          if (clip.durationMs < MIN_MS || !clip.blob.size) {
            this.setState("idle", "No te escuché")
            return
          }
          this.clip = { ...clip, caseId }
          this.transcribe()
        },
        onError: () => this.setState("idle", "Falló la grabación. Puedes escribir.")
      })
      if (started) this.setState("recording", `Grabando. Máximo ${MAX_MS / 1000} segundos.`)
    } catch (error) {
      const denied = ["NotAllowedError", "SecurityError"].includes(error?.name)
      this.setState("idle", denied ? "Permite el uso del micrófono o escribe." : "Micrófono no disponible. Puedes escribir.")
    }
  }

  async transcribe(retry = false) {
    if (!this.clip) return

    const { blob, mimeType, durationMs, caseId } = this.clip
    const form = new FormData()
    form.append("audio", blob, `dictado.${recordingExtension(mimeType)}`)
    form.append("duration_ms", String(durationMs))
    if (caseId) form.append("field_case_id", caseId)

    this.setState("transcribing")
    const request = new AbortController()
    this.request = request
    const timer = setTimeout(() => request.abort(), REQUEST_TIMEOUT_MS)
    try {
      const response = await fetch(this.url, {
        method: "POST",
        credentials: "same-origin",
        headers: {
          Accept: "application/json",
          "X-CSRF-Token": document.querySelector("meta[name=csrf-token]")?.content
        },
        body: form,
        signal: request.signal
      })
      if (this.request !== request) return
      if (response.status === 502 || response.status === 504) throw new Error("Transcription failed")
      if (!response.ok) {
        this.clip = null
        this.setState("idle", "Dictado no disponible. Puedes escribir.")
        return
      }

      const { text, dictation_id: dictationId } = await response.json()
      if (this.request !== request) return
      if (typeof text !== "string") throw new Error("Invalid transcription response")
      this.clip = null
      if (!text.trim()) {
        this.setState("idle", "No te escuché")
        return
      }

      this.draftPrefix = ""
      this.raw = text
      this.dictationIds = dictationId ? [ dictationId ] : []
      this.input.value = text.trim()
      this.setState("idle", "")
    } catch {
      if (this.request !== request) return
      if (retry) {
        this.clip = null
        this.setState("idle", "Falló el dictado. Puedes escribir.")
      } else {
        this.setState("retry", "Falló la conexión. Reintenta o escribe.")
      }
    } finally {
      clearTimeout(timer)
      if (this.request === request) this.request = null
    }
  }

  inputChanged() {
    if (!this.input.value.trim()) {
      this.raw = null
      this.dictationIds = []
      this.draftPrefix = ""
    }
    if (this.state === "retry") {
      this.clip = null
      this.setState("idle")
    } else {
      this.updateDraft()
    }
  }

  startClock() {
    this.stopClock()
    this.startedAt = Date.now()
    this.elapsed = "0:00"
    this.clock = setInterval(() => {
      const total = Math.min(MAX_MS / 1000, Math.floor((Date.now() - this.startedAt) / 1000))
      this.elapsed = `${Math.floor(total / 60)}:${String(total % 60).padStart(2, "0")}`
      if (this.state === "recording") {
        this.status.textContent = `Grabando ${this.elapsed}. Máximo ${MAX_MS / 1000} segundos.`
      }
      this.notify()
    }, 250)
  }

  stopClock() {
    clearInterval(this.clock)
    this.clock = null
  }

  notify() {
    const capturing = [ "starting", "recording", "transcribing", "retry" ].includes(this.state)
    this.onDraft?.({
      editing: capturing || Boolean(this.raw && this.input.value.trim()),
      capturing,
      recording: this.state === "recording",
      elapsed: this.elapsed || "0:00"
    })
  }

  updateDraft() {
    const text = this.raw ? this.input.value : ""
    this.readButton.hidden = true
    this.notify()
    const terms = [...new Set(text.match(TECHNICAL_TEXT) || [])].slice(0, 8)
    const marks = terms.map((term) => {
      const mark = document.createElement("mark")
      mark.className = "rounded bg-amber-100 px-1 text-amber-950"
      mark.textContent = term
      return mark
    })
    this.highlights.replaceChildren(...marks)
    this.highlights.hidden = marks.length === 0
    this.highlights.classList.toggle("flex", marks.length > 0)
  }

  read() {
    const text = this.input.value.trim()
    if (!text || !this.raw) return
    if (typeof this.onSpeak === "function") {
      this.onSpeak(text)
      return
    }
    this.status.textContent = "Audio no disponible en este dispositivo."
  }

  cancelCapture() {
    const request = this.request
    this.request = null
    request?.abort()
    this.recording.cancel()
    this.clip = null
    this.setState("idle")
  }

  reset() {
    this.raw = null
    this.dictationIds = []
    this.draftPrefix = ""
    this.cancelCapture()
  }
}
