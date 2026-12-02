import { AudioRecording, recordingExtension } from "audio/recording"

const MIN_MS = 800
const MAX_MS = 45_000
const REQUEST_TIMEOUT_MS = 25_000
const TECHNICAL_TEXT = /(?<![\p{L}\p{N}])(?:[+-]?\d+(?:[.,]\d+)?\s*(?:Vcc|Vca|mV|V|mA|A|kΩ|Ω|Hz|mm|cm|m\/s|°C|%)|(?=[A-Z0-9/-]*\d)[A-Z][A-Z0-9]*(?:[-/][A-Z0-9]+)*\+?|0\d+)(?![\p{L}\p{N}])/gu

export class FieldDictation {
  constructor({ input, button, readButton, status, highlights, url }) {
    Object.assign(this, { input, button, readButton, status, highlights, url })
    this.recording = new AudioRecording()
    this.setState("idle")
  }

  setState(state, message = "") {
    this.state = state
    this.button.dataset.state = state
    this.button.textContent = {
      starting: "Abriendo micrófono…",
      recording: "Detener dictado",
      retry: "Reintentar dictado",
      transcribing: "Transcribiendo…"
    }[state] || "Dictar"
    this.setDisabled(this.disabled)
    this.status.textContent = message
    this.updateDraft()
  }

  setDisabled(disabled) {
    this.disabled = disabled
    this.button.disabled = disabled || this.state === "starting" || this.state === "transcribing"
    this.readButton.disabled = disabled || this.state !== "idle"
  }

  async toggle(caseId) {
    if (this.state === "recording") return this.recording.stop()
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

      const previous = this.input.value
      const replace = this.raw && previous === this.originalDraft
      if (!replace) {
        this.draftPrefix = previous.trim()
      } else if (this.draftPrefix && !previous.startsWith(`${this.draftPrefix}\n`)) {
        this.draftPrefix = ""
      }
      this.raw = this.raw && !replace ? [this.raw, text].join("\n") : text
      this.dictationIds = [...(replace ? [] : this.dictationIds || []), ...(dictationId ? [dictationId] : [])].slice(-20)
      this.input.value = [this.draftPrefix, text.trim()].filter(Boolean).join("\n")
      this.setState("idle", "Revisa el dictado antes de enviarlo.")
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

  updateDraft() {
    const text = this.raw ? this.input.value : ""
    this.readButton.hidden = !text.trim()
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

    try {
      const utterance = new SpeechSynthesisUtterance(text)
      utterance.lang = "es-CL"
      utterance.onerror = ({ error }) => {
        if (!["canceled", "interrupted"].includes(error)) this.status.textContent = "Audio no disponible en este dispositivo."
      }
      window.speechSynthesis.cancel()
      window.speechSynthesis.speak(utterance)
    } catch {
      this.status.textContent = "Audio no disponible en este dispositivo."
    }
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
