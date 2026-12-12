// app/javascript/controllers/rag_chat_controller.js

import { Controller } from "@hotwired/stimulus"
import { createConsumer } from "@rails/actioncable"
import { FieldDictation } from "rag/field_dictation"
import { matchesLanguage, playbackSegments, spokenLabels, QUESTION_PAUSE_MS, readVoiceChoice, resolveVoice, SPOKEN_PREVIEW, voiceKey, voiceLanguageLabel, voicesForLanguage, writeVoiceChoice } from "rag/spoken_voice"
import { renderSources } from "rag/sources_renderer"
import { formatAnswerForWeb } from "rag/answer_presenter"
import { hasSelectableEvidenceCards, renderEvidenceResolution } from "rag/evidence_cards_renderer"
import ImageLightboxController from "controllers/image_lightbox_controller"

export default class extends Controller {
  static targets = ["input", "sendButton", "messages", "chatContainer", "fileInput", "filePreview", "imageThumb", "imageThumbButton", "docPreview", "docIcon", "fileName", "inputStack", "archivosTabBtn", "chatTabBtn", "archivosPanel", "chatPanel", "sourcesBadge", "caseFocusScope", "caseFocusSummary", "caseFocusClear", "caseHistoryMenu", "caseList", "caseMore", "caseTitle", "caseNotice", "voiceButton", "voiceRead", "voiceStatus", "voiceHighlights", "voiceTimer", "mobileCases", "caseWorkspace", "mobileCaseList", "voiceDraftSlot", "voiceDraftHome", "composerRow", "attachButton", "accountSheet", "citationSheet", "citationPassage", "citationFrom", "spokenVoice", "spokenVoicePreview", "spokenVoiceUse", "spokenVoiceStatus"]
  // locale: chat chrome's own language state (notices/invites/nudges/errors).
  // Deliberately NOT derived from document.documentElement.lang — that reflects
  // the Devise auth-time locale switcher (session[:locale]), which must never
  // leak into the response-language policy (P0 idioma). Defaults to Spanish and
  // only moves to "en" when the server tells us the actual response_locale for
  // a given answer (JSON from /rag/ask or the photo_analyzed KbSync broadcast).
  static values = { showSources: Boolean, evidenceCards: Boolean, caseHistory: Boolean, resolutionCopy: Object, locale: { type: String, default: "es" } }

  static MAX_IMAGE_SIZE = 3.75 * 1024 * 1024  // 3.75 MB (Bedrock KB ingest limit, after compression)
  static MAX_IMAGE_INPUT_SIZE = 25 * 1024 * 1024  // 25 MB (raw camera file before Canvas)
  static MAX_DOC_SIZE = 50 * 1024 * 1024     // 50 MB (Bedrock KB limit for documents)
  static SUPPORTED_IMAGE_TYPES = ["image/png", "image/jpeg", "image/gif", "image/webp"]
  static SUPPORTED_DOC_TYPES = ["text/plain", "text/markdown", "text/html", "text/csv", "application/pdf", "application/vnd.openxmlformats-officedocument.wordprocessingml.document", "application/msword", "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet", "application/vnd.ms-excel", "application/vnd.ms-powerpoint", "application/vnd.openxmlformats-officedocument.presentationml.presentation"]
  static DOC_EXTENSIONS = [".txt", ".md", ".html", ".csv", ".pdf", ".doc", ".docx", ".xls", ".xlsx", ".ppt", ".pptx"]
  static BINARY_DOC_EXTENSIONS = [".pdf", ".doc", ".docx", ".xls", ".xlsx", ".ppt", ".pptx"]

  // First warm nudge shown inside the loading bubble — upload: if `indexed` has not
  // arrived; text query: if `ask()` has not resolved. Gives the technician human
  // company while waiting on flaky field connections.
  static CHAT_WARM_NUDGE_MS = 15 * 1000

  // Last-resort stall notice for text queries if `ask()` still hasn't resolved.
  // Prompts reload because this usually means the request or response got stuck.
  // WebSockets can drop on flaky mobile networks (technician inside an elevator
  // shaft) and Solid Cable does not replay missed messages.
  static CHAT_STALL_HINT_MS = 90 * 1000

  // Uploads can include long manuals that finish through async Batch before the
  // KB `indexed` event. Give them more room before showing a recovery hint.
  static CHAT_UPLOAD_STALL_HINT_MS = 3 * 60 * 1000

  // Back-compat aliases so the indexing path keeps working without rename churn.
  static get INDEXING_NUDGE_MS() { return this.CHAT_WARM_NUDGE_MS }
  static get INDEXING_STALL_MS() { return this.CHAT_UPLOAD_STALL_HINT_MS }

  // Typing dots inside the assistant bubble while waiting for KB indexing or retry copy.
  static INDEXING_TYPING_DOTS_HTML =
    `<span style="display:inline-flex;gap:5px;align-items:center;padding:2px 0;">` +
    `<span class="chat-typing-dot"></span>` +
    `<span class="chat-typing-dot"></span>` +
    `<span class="chat-typing-dot"></span>` +
    `</span>`

  // SVG icons for message avatars (mobile + desktop)
  static USER_SVG = `<svg xmlns="http://www.w3.org/2000/svg" width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M19 21v-2a4 4 0 0 0-4-4H9a4 4 0 0 0-4 4v2"/><circle cx="12" cy="7" r="4"/></svg>`
  static BOT_SVG  = `<svg xmlns="http://www.w3.org/2000/svg" width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 8V4H8"/><rect width="16" height="12" x="4" y="8" rx="2"/><path d="M2 14h2"/><path d="M20 14h2"/><path d="M15 13v2"/><path d="M9 13v2"/></svg>`

  connect() {
    this.playback = null
    this.pendingFile = null
    this.pendingFieldPhotoId = null
    this.pendingPhotoCorrelationId = null
    this.pendingUploadType = null
    this.indexingLoadingId = null
    this.kbSyncInProgress = false
    this.retryNoticeId = null
    this.indexingNudgeTimer = null
    this.indexingStallTimer = null
    this.indexingStallNoticeId = null
    this.queryNudgeTimer = null
    this.queryStallTimer = null
    this.queryStallNoticeId = null
    this._activeMobileTab = "chat"
    this._focusQueue = Promise.resolve()
    this._focusBusy = 0
    this._focusSawFailure = false
    this._documentPinWait = null
    this._resolveDocumentPinWait = null
    this.subscribeToKbSync()
    this.setupMobileTabs()
    this.setupKeyboardLift()
    if (this.caseHistoryValue) {
      if (this.hasVoiceButtonTarget) {
        this.fieldDictation = new FieldDictation({
          input: this.inputTarget,
          button: this.voiceButtonTarget,
          readButton: this.voiceReadTarget,
          status: this.voiceStatusTarget,
          highlights: this.voiceHighlightsTarget,
          url: this.voiceButtonTarget.dataset.transcribeUrl,
          onDraft: (active) => this.showVoiceDraft(active),
          onSpeak: (text) => this.speakAnswer(text, this.localeValue || "es", null, "manual")
        })
      }
      this.caseSends = new Set()
      this.caseView = 0
      this.openingSend = false
      this.caseFocusObserver = new MutationObserver((changes) => {
        const docRowsAdded = changes.some((change) => Array.from(change.addedNodes).some((node) =>
          node.nodeType === Node.ELEMENT_NODE && (node.matches("[data-doc-id]") || node.querySelector("[data-doc-id]"))
        ))
        if (docRowsAdded && this.caseFocusIds) this.applyServerFocus([...this.caseFocusIds])
      })
      this.caseFocusObserver.observe(this.element, { childList: true, subtree: true })
      const savedCase = new URL(location.href).searchParams.get("caso")
      if (savedCase && /^\d+$/.test(savedCase)) this.openCase(savedCase)
      else {
        this.applyServerFocus([])
        if (this.hasMobileCasesTarget) this.showMobileCases()
        else this.showMobileWorkspace()
      }
    } else {
      this.showMobileWorkspace()
    }
    this._onCitationClick = (event) => this.openCitation(event)
    this.element.addEventListener("click", this._onCitationClick)
    this._onVoicesChanged = () => {
      if (this.hasAccountSheetTarget && !this.accountSheetTarget.hidden) this.refreshSpokenVoices()
    }
    window.speechSynthesis?.addEventListener("voiceschanged", this._onVoicesChanged)
    // Auto-focus only on desktop. On mobile, programmatic focus after a
    // navigation (e.g. Devise login redirect) opens the on-screen keyboard
    // immediately, shifting the layout up and hiding the nav + tab bar.
    if (window.innerWidth >= 768) {
      this.inputTarget?.focus()
    }
  }

  disconnect() {
    if (this._onCitationClick) this.element.removeEventListener("click", this._onCitationClick)
    if (this._onVoicesChanged) window.speechSynthesis?.removeEventListener("voiceschanged", this._onVoicesChanged)
    this.stopPlayback("interrupted")
    this.fieldDictation?.reset()
    clearTimeout(this.casePoll)
    this.caseFocusObserver?.disconnect()
    this.caseView++
    this.kbSyncSubscription?.unsubscribe()
    window.removeEventListener("resize", this._onResize)
    this.teardownKeyboardLift()
    this.clearIndexingNudgeTimer()
    this.clearIndexingStallTimer()
    this.clearQueryNudgeTimer()
    this.clearQueryStallTimer()
  }

  subscribeToKbSync() {
    if (window.location.pathname !== "/" && window.location.pathname !== "/home") return

    const controller = this
    const consumer = createConsumer()
    this.kbSyncSubscription = consumer.subscriptions.create("KbSyncChannel", {
      received(data) {
        controller._setLocale(data.response_locale)

        if (data.status === "photo_analyzed") {
          if (!controller.matchesPendingPhoto(data)) return

          controller.kbSyncInProgress = false
          controller.clearIndexingNudgeTimer()
          controller.clearRetryFallbackNotice()
          controller.clearIndexingStallTimer()
          if (controller.indexingLoadingId) {
            controller.removeMessage(controller.indexingLoadingId)
            controller.indexingLoadingId = null
          }
          controller.addImageSummaryMessage(data)
          controller.pendingPhotoCorrelationId = null
          controller.pendingUploadType = null
          return
        }

        if (data.status === "photo_question_answered") {
          if (!controller.matchesPendingPhoto(data)) return

          controller.kbSyncInProgress = false
          controller.clearIndexingNudgeTimer()
          controller.clearRetryFallbackNotice()
          controller.clearIndexingStallTimer()
          if (controller.indexingLoadingId) {
            controller.removeMessage(controller.indexingLoadingId)
            controller.indexingLoadingId = null
          }
          controller.addPhotoQuestionAnswer(data)
          controller.pendingPhotoCorrelationId = null
          controller.pendingUploadType = null
          return
        }

        if (data.status === "failed" && data.correlation_id?.startsWith("photo:")) {
          if (!controller.matchesPendingPhoto(data)) return

          controller.kbSyncInProgress = false
          controller.clearIndexingNudgeTimer()
          controller.clearRetryFallbackNotice()
          controller.clearIndexingStallTimer()
          if (controller.indexingLoadingId) {
            controller.removeMessage(controller.indexingLoadingId)
            controller.indexingLoadingId = null
          }
          if (data.message) controller.addMessage(data.message, "error")
          controller.pendingPhotoCorrelationId = null
          controller.pendingUploadType = null
          return
        }

        if (data.status === "retrying") {
          controller.updateIndexingLoadingForRetry(data)
          controller.clearIndexingNudgeTimer()
          controller.clearIndexingStallTimer()
          controller.startIndexingStallTimer()
          return
        }

        if (data.status === "partial_failed") {
          if (data.message) controller.addMessage(data.message, "assistant")
          return
        }

        if (data.status === "indexed" && data.processing_scope === "urgent_pages") {
          controller.clearIndexingNudgeTimer()
          controller.clearRetryFallbackNotice()
          controller.clearIndexingStallTimer()
          controller.refreshDocuments()
          controller.addIndexedMessage(data)
          if (controller.indexingLoadingId) {
            controller.setIndexingLoadingAcknowledgment(controller._indexingWarmCopy("full"))
            controller.startIndexingNudgeTimer()
            controller.startIndexingStallTimer()
          }
          return
        }

        if (data.status === "indexed" || data.status === "failed") {
          controller.kbSyncInProgress = false
          controller.clearIndexingNudgeTimer()
          controller.clearRetryFallbackNotice()
          controller.clearIndexingStallTimer()
          if (controller.indexingLoadingId) {
            controller.removeMessage(controller.indexingLoadingId)
            controller.indexingLoadingId = null
          }
          controller.refreshDocuments()
          if (data.status === "indexed") {
            if (data.summary) {
              controller.addImageSummaryMessage(data)
            } else {
              controller.addIndexedMessage(data)
            }
          } else if (data.message) {
            controller.addMessage(data.message, "error")
          }

          controller.releaseDocumentPinWait()
          controller.pendingUploadType = null
        }
      }
    })
  }

  // Serial pin/unpin. A rejected request does not stop the next one.
  enqueueFocusMutation(task) {
    this._focusBusy += 1
    const run = this._focusQueue.then(() => task(), () => task())
    this._focusQueue = run.catch(() => {})
    return run.finally(() => {
      this._focusBusy -= 1
    })
  }

  beginDocumentPinWait() {
    if (this._documentPinWait) return

    this._documentPinWait = new Promise((resolve) => {
      this._resolveDocumentPinWait = resolve
    })
  }

  releaseDocumentPinWait() {
    const resolve = this._resolveDocumentPinWait
    this._documentPinWait = null
    this._resolveDocumentPinWait = null
    resolve?.()
  }

  // Ask waits for the pin the technician just made, and for their own upload
  // to finish selecting. A failed pin keeps the typed question. A failed or
  // stalled upload releases the wait and the question can go out.
  async awaitDocumentFocus() {
    if (this._focusBusy > 0) {
      this._focusSawFailure = false
      let guard = 0
      while (this._focusBusy > 0 && guard < 30) {
        const queue = this._focusQueue
        await queue
        guard += 1
      }
      if (this._focusSawFailure) return false
    }

    if (this._documentPinWait) await this._documentPinWait
    return true
  }

  clickAttach() {
    this.fileInputTarget.click()
  }

  selectFile(event) {
    const file = event.target.files[0]
    if (!file) return

    const isImage = this.constructor.SUPPORTED_IMAGE_TYPES.includes(file.type)
    const isDoc = this.constructor.SUPPORTED_DOC_TYPES.includes(file.type) ||
      this.constructor.DOC_EXTENSIONS.some(ext => file.name.toLowerCase().endsWith(ext))

    if (!isImage && !isDoc) {
      this.addMessage("Formato no soportado. Imágenes: PNG, JPEG, GIF o WebP (máx. 3.75 MB). Documentos: .txt, .md, .html, .csv, .pdf, .doc, .docx, .xls, .xlsx, .ppt, .pptx (máx. 50 MB).", "error")
      this.removeFile()
      return
    }

    const maxSize = isImage ? this.constructor.MAX_IMAGE_INPUT_SIZE : this.constructor.MAX_DOC_SIZE
    if (file.size > maxSize) {
      const msg = isImage
        ? "La imagen excede el límite de 25 MB. Comprímela o reduce su tamaño."
        : "El documento excede el límite de 50 MB."
      this.addMessage(msg, "error")
      this.removeFile()
      return
    }

    if (isImage) {
      const reader = new FileReader()
      reader.onload = (e) => {
        this.compressImageOnClient(e.target.result).then(({ base64, dataUrl, bytes }) => {
          if (bytes > this.constructor.MAX_IMAGE_SIZE) {
            this.addMessage("La imagen excede el límite de 3.75 MB (Knowledge Base). Comprímela o reduce su tamaño.", "error")
            this.removeFile()
            return
          }
          this.pendingFile = { data: base64, media_type: "image/jpeg", filename: file.name, type: "image" }
          this.keepOriginal(file)
          this.showPreview(dataUrl, file.name, "image")
        }).catch(() => {
          // Fallback: send as-is if Canvas fails (e.g. cross-origin taint)
          if (file.size > this.constructor.MAX_IMAGE_SIZE) {
            this.addMessage("La imagen excede el límite de 3.75 MB (Knowledge Base). Comprímela o reduce su tamaño.", "error")
            this.removeFile()
            return
          }
          const base64Data = e.target.result.split(",")[1]
          this.pendingFile = { data: base64Data, media_type: file.type, filename: file.name, type: "image" }
          this.keepOriginal(file)
          this.showPreview(e.target.result, file.name, "image")
        })
      }
      reader.readAsDataURL(file)
    } else {
      const isBinary = this.constructor.BINARY_DOC_EXTENSIONS.some(ext => file.name.toLowerCase().endsWith(ext))
      if (isBinary) {
        file.arrayBuffer().then((buffer) => {
          const base64Data = this.arrayBufferToBase64(buffer)
          const mimeType = this.getDocMimeType(file.name, file.type)
          this.pendingFile = { data: base64Data, media_type: mimeType, filename: file.name, type: "document" }
          this.showPreview(null, file.name, "document")
        }).catch(() => {
          this.addMessage("Error al leer el archivo.", "error")
          this.removeFile()
        })
      } else {
        const reader = new FileReader()
        reader.onload = (e) => {
          const text = e.target.result
          const base64Data = btoa(unescape(encodeURIComponent(text)))
          const mimeType = this.getDocMimeType(file.name, file.type)
          this.pendingFile = { data: base64Data, media_type: mimeType, filename: file.name, type: "document" }
          this.showPreview(null, file.name, "document")
        }
        reader.readAsText(file, "UTF-8")
      }
    }
  }

  getDocMimeType(filename, fallbackType) {
    const ext = (filename || "").toLowerCase().split(".").pop()
    const map = {
      txt: "text/plain", md: "text/markdown", html: "text/html", csv: "text/csv",
      pdf: "application/pdf", doc: "application/msword", docx: "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
      xls: "application/vnd.ms-excel", xlsx: "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
      ppt: "application/vnd.ms-powerpoint", pptx: "application/vnd.openxmlformats-officedocument.presentationml.presentation"
    }
    return map[ext] || fallbackType || "application/octet-stream"
  }

  arrayBufferToBase64(buffer) {
    const bytes = new Uint8Array(buffer)
    let binary = ""
    const chunk = 8192
    for (let i = 0; i < bytes.length; i += chunk) {
      binary += String.fromCharCode.apply(null, bytes.subarray(i, i + chunk))
    }
    return btoa(binary)
  }

  // Compresses an image client-side via Canvas before uploading.
  // Resizes to MAX_DIMENSION and encodes as JPEG at the given quality.
  // Returns { base64: string, dataUrl: string, bytes: number } — bytes is blob.size,
  // the same magnitude the server compares against MAX_BINARY_BYTES.
  compressImageOnClient(dataUrl, maxDim = 1024, quality = 0.82) {
    return new Promise((resolve, reject) => {
      const img = new Image()
      img.onerror = reject
      img.onload = () => {
        let { width, height } = img
        if (width > maxDim || height > maxDim) {
          const ratio = Math.min(maxDim / width, maxDim / height)
          width  = Math.round(width  * ratio)
          height = Math.round(height * ratio)
        }
        const canvas = document.createElement("canvas")
        canvas.width  = width
        canvas.height = height
        canvas.getContext("2d").drawImage(img, 0, 0, width, height)
        canvas.toBlob((blob) => {
          if (!blob) { reject(new Error("Canvas toBlob failed")); return }
          const reader = new FileReader()
          reader.onerror = reject
          reader.onload = (e) => {
            const resultDataUrl = e.target.result
            resolve({ base64: resultDataUrl.split(",")[1], dataUrl: resultDataUrl, bytes: blob.size })
          }
          reader.readAsDataURL(blob)
        }, "image/jpeg", quality)
      }
      img.src = dataUrl
    })
  }

  showPreview(imageDataUrl, name, fileType) {
    const image = fileType === "image"
    if (this.hasImageThumbButtonTarget) this.imageThumbButtonTarget.hidden = !image
    if (this.hasDocPreviewTarget) this.docPreviewTarget.hidden = image
    this.imageThumbTarget.style.display = image ? "block" : "none"
    this.imageThumbTarget.src = imageDataUrl || ""
    this.fileNameTargets.forEach((node) => { node.textContent = name })
    this.filePreviewTarget.style.display = "block"
    if (!image) this.releaseOriginal()
    if (image && this.hasVoiceDraftSlotTarget && !this.voiceDraftSlotTarget.hidden && window.innerWidth < 768) {
      this.parkFilePreview(true)
    }
  }

  // The camera file stays on the device until send. The viewer reads it from
  // this blob URL; the chip keeps the smaller preview.
  keepOriginal(file) {
    this.releaseOriginal()
    if (file) this.pendingOriginalUrl = URL.createObjectURL(file)
  }

  releaseOriginal() {
    if (!this.pendingOriginalUrl) return
    URL.revokeObjectURL(this.pendingOriginalUrl)
    this.pendingOriginalUrl = null
  }

  openPendingImage(event) {
    event?.preventDefault?.()
    const full = this.pendingOriginalUrl || this.imageThumbTarget.src
    if (!full) return
    // Closing via browser history can restore the page and discard the composer.
    ImageLightboxController.present({
      fullUrl: full,
      thumbUrl: this.imageThumbTarget.src || full,
      name: this.hasFileNameTarget ? this.fileNameTarget.textContent : "",
      opener: event?.currentTarget,
      useHistory: false
    })
  }

  openStoredImage(event) {
    event?.preventDefault?.()
    const button = event.currentTarget
    const full = button.dataset.imageUrl
    if (!full) return
    const thumb = button.querySelector("img")?.getAttribute("src") || full
    ImageLightboxController.present({ fullUrl: full, thumbUrl: thumb, opener: button })
  }

  removeFile() {
    this.pendingFile = null
    this.releaseOriginal()
    this.fileInputTarget.value = ""
    this.filePreviewTarget.style.display = "none"
    if (this.hasImageThumbButtonTarget) this.imageThumbButtonTarget.hidden = true
  }

  toggleVoice(event) {
    event?.preventDefault()
    this.stopPlayback("interrupted")
    this.fieldDictation?.toggle(this.caseId)
  }

  readVoice() {
    this.fieldDictation?.read()
  }

  voiceDraftChanged() {
    this.fieldDictation?.inputChanged()
  }

  async sendMessage(event) {
    event.preventDefault()

    const question = this.inputTarget.value.trim()
    const hasFile = this.pendingFile !== null

    if (!question && !hasFile) return
    if (this.caseHistoryValue && (!hasFile || this.pendingFile.type === "image")) {
      await this.sendCaseTurn(question, this.pendingFile)
      return
    }
    if (!await this.awaitDocumentFocus()) return

    this.fieldDictation?.reset()
    this.legacySending = true
    this.switchToChatTab()
    this.disableForm()

    if (hasFile) {
      if (this.pendingFile.type === "image") {
        this.addImageMessage(this.imageThumbTarget.src, question)
      } else {
        this.addDocumentMessage(this.pendingFile.filename, question)
      }
    } else {
      this.addMessage(question, "user")
    }

    this.inputTarget.value = ""
    const fileToSend = this.pendingFile
    this.removeFile()
    this.pendingFieldPhotoId = null

    const loadingId = this.addLoadingMessage()
    const ragTextQuery = !fileToSend
    if (ragTextQuery) this.startQueryWaitTimers(loadingId)

    try {
      const data = await this.ask(question, fileToSend)
      this._setLocale(data.response_locale)

      if (data.status !== "success") {
        this.removeMessage(loadingId)
        throw new Error(data.message || "Unknown error")
      }

      // For image/document uploads, KEEP the same dots bubble alive until
      // KbSyncChannel signals "indexed" (or "failed"). Show an immediate warm
      // acknowledgment inside the bubble, then a nudge at 10 s if still waiting.
      if (data.images_uploaded?.length) {
        this.indexingLoadingId = loadingId
        this.kbSyncInProgress = true
        this.pendingUploadType = "image"
        this.pendingPhotoCorrelationId = data.correlation_id
        this.setIndexingLoadingAcknowledgment(data.answer || this._indexingWarmCopy("ack"))
        this.startIndexingNudgeTimer()
        this.startIndexingStallTimer()
        this.refreshDocuments()
      } else if (data.documents_uploaded?.length) {
        this.indexingLoadingId = loadingId
        this.kbSyncInProgress = true
        this.pendingUploadType = "document"
        this.beginDocumentPinWait()
        const uploadAck = question ? this._indexingWarmCopy("ack") : (data.answer || this._indexingWarmCopy("ack"))
        this.setIndexingLoadingAcknowledgment(uploadAck)
        this.startIndexingNudgeTimer()
        this.startIndexingStallTimer()
        this.refreshDocuments()
        if (question) this.renderAssistantAnswer(data)
      } else {
        this.removeMessage(loadingId)
        this.renderAssistantAnswer(data)
      }
    } catch (error) {
      this.removeMessage(loadingId)
      const lang = this.localeValue
      const friendlyError = lang.startsWith("en")
        ? "Something went wrong on my end. Please try again in a moment."
        : "Algo falló de mi parte. Inténtalo de nuevo en un momento."
      this.addMessage(friendlyError, "error")
    } finally {
      this.legacySending = false
      if (ragTextQuery) {
        this.clearQueryNudgeTimer()
        this.clearQueryStallTimer()
      }
      this.enableForm()
    }
  }

  async caseRequest(path, body, { signal } = {}) {
    const response = await fetch(path, {
      method: body ? "POST" : "GET",
      headers: { ...this._jsonHeaders(), "Accept-Language": this.localeValue },
      credentials: "same-origin",
      signal,
      body: body && JSON.stringify(body)
    })
    const data = await response.json().catch(() => ({}))
    if (!response.ok) {
      const error = new Error(data.message || data.error || String(response.status))
      error.status = response.status
      error.payload = data
      throw error
    }
    return data
  }

  newCase() {
    if (this.caseLoading || this.legacySending || this.kbSyncInProgress || this.openingSend) return
    if (this.caseId && this.caseSends.has(this.caseId)) return

    clearTimeout(this.casePoll)
    this.caseView = (this.caseView || 0) + 1
    this.fieldDictation?.reset()
    this.caseId = null
    this.caseMode = null
    this.casePending = null
    this.caseCreationKey = null
    this.unsentCaseTurn = null
    this.caseNoticeTarget.textContent = ""
    this.setCaseTitle("")
    this.showMobileWorkspace()
    this.inputTarget.value = ""
    this.pendingFieldPhotoId = null
    this.removeFile()
    this.messagesTarget.replaceChildren()
    this.applyServerFocus([])
    const url = new URL(location.href)
    url.searchParams.delete("caso")
    history.replaceState(history.state, "", url)
    this.switchToChatTab()
    this.updateCaseComposer()
    if (window.innerWidth >= 768) this.inputTarget.focus()
  }

  listCases(event) {
    if (!event.currentTarget.open) return

    this.caseListTarget.replaceChildren()
    this.caseCursor = null
    return this.moreCases()
  }

  closeCaseHistoryOutside(event) {
    const menu = this.caseHistoryMenuTarget
    if (menu.open && !event.composedPath().includes(menu)) menu.open = false
  }

  async moreCases() {
    const params = new URLSearchParams()
    if (this.caseCursor) params.set("cursor", this.caseCursor)
    this.caseMoreTarget.hidden = true
    try {
      const data = await this.caseRequest(`/field_cases?${params}`)
      for (const entry of data.cases) {
        this.appendHistoryRow(this.caseListTarget, entry, { mobile: false })
      }
      if (!this.caseCursor && !data.cases.length) this.caseListTarget.textContent = "Aún no hay casos."
      this.caseCursor = data.next_cursor
      this.caseMoreTarget.hidden = !this.caseCursor
    } catch {
      this.caseNoticeTarget.textContent = "No se pudo cargar el historial."
    }
  }

  chooseCase(event) {
    if (this.caseLoading || this.legacySending || this.kbSyncInProgress) return

    event.currentTarget.closest("details").open = false
    return this.openCase(event.currentTarget.dataset.caseId)
  }

  async openCase(id, { speakTurnId } = {}) {
    this.stopPlayback("interrupted")
    clearTimeout(this.casePoll)
    const view = ++this.caseView
    const switched = this.caseId !== id
    if (switched) this.fieldDictation?.cancelCapture()
    this.caseLoading = true
    this.disableForm()
    try {
      const base = `/field_cases/${id}`
      let page = await this.caseRequest(base)
      const kase = page.case
      const turns = [...page.turns]
      while (page.next_after_sequence) {
        page = await this.caseRequest(`${base}?after_sequence=${page.next_after_sequence}`)
        turns.push(...page.turns)
      }
      if (view !== this.caseView) return

      this.caseId = id
      this.caseMode = kase.mode
      this.caseNoticeTarget.textContent = ""
      this.setCaseTitle(kase.title || `Caso ${id}`)
      this.showMobileWorkspace()
      const url = new URL(location.href)
      url.searchParams.set("caso", id)
      history.replaceState(history.state, "", url)
      if (switched) {
        this.inputTarget.value = ""
        this.fieldDictation?.reset()
        this.pendingFieldPhotoId = null
        this.removeFile()
        this.switchToChatTab()
      }
      this.applyServerFocus(page.case.document_focus.map((pin) => pin.kb_document_id))
      this.messagesTarget.replaceChildren()
      this.casePending = null
      for (const turn of turns) this.renderCaseTurn(turn, turn.id === speakTurnId)
      this.paintCaseFocus()
      this.revealLatestAnswer()
      if (this.casePending) this.watchCaseTurn(id, this.casePending, view)
    } catch {
      if (view === this.caseView) this.caseNoticeTarget.textContent = "No se pudo abrir el caso. Intenta de nuevo."
    } finally {
      if (view === this.caseView) {
        this.caseLoading = false
        this.updateCaseComposer()
      }
    }
  }

  renderCaseTurn(turn, autoSpeak) {
    const saved = turn.response || {}
    if (turn.kind === "photo" && turn.field_photo_id) {
      this.addImageMessage(`/field_photos/${encodeURIComponent(turn.field_photo_id)}`, turn.message)
    } else {
      this.addMessage(turn.message, "user")
    }
    // The technician knows the labels they dictated, and the case already
    // showed those of its earlier answers: the voice does not spell them.
    this.noteLabels(turn.message)
    if (turn.status === "completed" && !autoSpeak) this.noteLabels(saved.spoken || saved.published_text)
    if (turn.status === "completed") {
      this._setLocale(saved.render?.response_locale)
      this.renderAssistantAnswer({
        ...saved.render, answer: saved.published_text, spoken: saved.spoken,
        citations: saved.citations, provenance_segments: saved.provenance,
        playbackPath: `/field_cases/${encodeURIComponent(this.caseId)}/turns/${encodeURIComponent(turn.id)}/playback`
      }, autoSpeak)
    } else if (turn.status === "pending" && Date.parse(turn.lease_expires_at) > Date.now()) {
      this.casePending = turn
      this.addLoadingMessage()
    } else {
      this.addMessage(saved.render?.message || "El envío quedó sin respuesta. Puedes intentarlo de nuevo.", "error")
      if (turn.kind === "photo" && turn.field_photo_id) {
        const button = document.createElement("button")
        button.type = "button"
        button.className = "text-sm underline"
        button.textContent = "Reintentar análisis"
        button.addEventListener("click", () => this.retryCasePhoto(turn.id, button))
        this.messagesTarget.appendChild(button)
      }
    }
  }

  async retryCasePhoto(turnId, button) {
    const id = this.caseId
    const view = this.caseView
    button.disabled = true
    try {
      await this.caseRequest(`/field_cases/${id}/turns/${turnId}/retry_photo`, {})
      if (view === this.caseView) await this.openCase(id, { speakTurnId: turnId })
    } catch {
      if (view === this.caseView) this.caseNoticeTarget.textContent = "No se pudo reintentar el análisis."
    } finally {
      button.disabled = false
    }
  }

  watchCaseTurn(id, turn, view) {
    this.casePoll = setTimeout(async () => {
      if (view !== this.caseView) return

      if (Date.parse(turn.lease_expires_at) <= Date.now()) return this.openCase(id, { speakTurnId: turn.id })
      try {
        const data = await this.caseRequest(`/field_cases/${id}/turns/${turn.id}`)
        if (view !== this.caseView) return
        if (data.turn.status !== "pending") return this.openCase(id, { speakTurnId: turn.id })
      } catch {
        if (view !== this.caseView) return
      }
      this.watchCaseTurn(id, turn, view)
    }, 2000)
  }

  async recoverCaseSubmission(submission, view) {
    const keys = new URLSearchParams({ client_submission_id: submission.client_submission_id })
    if (submission.field_case_id) keys.set("field_case_id", submission.field_case_id)
    else keys.set("creation_key", submission.creation_key)

    this.caseNoticeTarget.textContent = "Comprobando si Danebo recibió tu consulta…"
    for (let attempt = 0; attempt < 3 && view === this.caseView; attempt++) {
      try {
        return await this.caseRequest(`/field_cases/submission?${keys}`, undefined, {
          signal: AbortSignal.timeout?.(4000)
        })
      } catch (failure) {
        if (failure.status && failure.status !== 404 && failure.status < 500) break
        if (attempt < 2 && view === this.caseView) await new Promise((resolve) => setTimeout(resolve, 1500))
      }
    }
    return null
  }

  async sendCaseTurn(question, file = null) {
    if (this.caseLoading || this.casePending || this.openingSend) return
    if (this.caseId && this.caseSends.has(this.caseId)) return

    const opening = !this.caseId
    if (opening) {
      this.openingSend = true
      this.caseCreationKey ||= crypto.randomUUID()
    }
    const id = this.caseId
    const view = this.caseView
    const voiceRaw = this.fieldDictation?.raw || null
    const dictationIds = [...(this.fieldDictation?.dictationIds || [])]
    if (!opening && (!await this.awaitDocumentFocus() || view !== this.caseView || this.caseSends.has(id))) return

    this.fieldDictation?.reset()
    this.switchToChatTab()
    let openingLoadingId = null
    if (opening) {
      openingLoadingId = this.addLoadingMessage()
      // A second requestSubmit in this same turn still has to dispatch submit.
      // Disabling the button before that call skips the handler and reloads the chat.
      queueMicrotask(() => {
        if (this.openingSend) this.disableForm()
      })
    } else {
      this.caseSends.add(id)
      this.updateCaseComposer()
      this.inputTarget.value = ""
      if (file) this.addImageMessage(this.imageThumbTarget.src, question)
      else this.addMessage(question, "user")
      this.addLoadingMessage()
    }
    const previous = this.unsentCaseTurn
    const submissionId = previous && previous.id === id && previous.question === question && previous.file === file &&
      previous.voiceRaw === voiceRaw && previous.dictationIds.join() === dictationIds.join()
      ? previous.submissionId : crypto.randomUUID()
    this.unsentCaseTurn = { id, question, file, voiceRaw, dictationIds, submissionId }
    const submission = opening
      ? {
          question,
          creation_key: this.caseCreationKey,
          client_submission_id: submissionId,
          kb_document_ids: [ ...(this.caseFocusIds || []) ]
        }
      : { question, field_case_id: id, client_submission_id: submissionId }
    if (voiceRaw) submission.voice_raw = dictationIds.length ? { raw: voiceRaw, dictation_ids: dictationIds } : voiceRaw
    if (file) submission.image = { data: file.data, media_type: file.media_type, filename: file.filename }
    let error
    let openedId = null
    let speakTurnId
    try {
      let data
      try {
        data = await this.caseRequest("/rag/ask", submission)
      } catch (failure) {
        if (failure.status !== 502 || view !== this.caseView) throw failure

        data = await this.recoverCaseSubmission(submission, view)
        if (!data?.field_case_id) {
          error = "No pudimos confirmar el envío. Puedes intentarlo de nuevo."
          return
        }
      }
      if (view === this.caseView) speakTurnId = data.field_turn?.id
      if (data.field_case_id) openedId = String(data.field_case_id)
      else error = "No se pudo enviar. Puedes intentarlo de nuevo."
    } catch (failure) {
      const stored = failure.payload && failure.payload.field_case_id
      if (stored) openedId = String(stored)
      else error = "No se pudo enviar. Puedes intentarlo de nuevo."
    } finally {
      if (opening) this.openingSend = false
      else this.caseSends.delete(id)
      const here = opening ? this.caseView === view && !this.caseId : this.caseId === id && !this.caseLoading
      if (here && openedId) {
        await this.openCase(openedId, { speakTurnId })
        if (this.caseId === openedId) {
          this.caseCreationKey = null
          this.unsentCaseTurn = null
          this.removeFile()
          error = null
        }
      }
      if (openingLoadingId) this.removeMessage(openingLoadingId)
      if (error && (opening ? this.caseView === view && !this.caseId : this.caseId === id)) {
        this.inputTarget.value = question
        if (this.fieldDictation) {
          this.fieldDictation.raw = voiceRaw
          this.fieldDictation.dictationIds = dictationIds
          this.fieldDictation.updateDraft()
        }
        this.caseNoticeTarget.textContent = error
        this.enableForm()
      }
    }
  }

  updateCaseComposer() {
    if (this.casePending || this.caseSends.has(this.caseId)) this.disableForm()
    else this.enableForm()
    this.paintCaseFocus()
  }

  async ask(question, file = null) {
    const payload = { question }
    if (file) {
      if (file.type === "image") {
        payload.image = { data: file.data, media_type: file.media_type, filename: file.filename }
      } else {
        payload.document = { data: file.data, media_type: file.media_type, filename: file.filename }
      }
    }
    if (this.pendingFieldPhotoId && !file) payload.field_photo_id = this.pendingFieldPhotoId
    const response = await fetch("/rag/ask", {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "Accept": "application/json",
        "Accept-Language": this.localeValue,
        "X-CSRF-Token": document.querySelector("meta[name=csrf-token]")?.content
      },
      credentials: "same-origin",
      body: JSON.stringify(payload)
    })

    if (!response.ok) {
      throw new Error(`Server error (${response.status})`)
    }

    return response.json()
  }

  /* UI helpers */

  disableForm() {
    this.inputTarget.disabled = true
    this.sendButtonTarget?.setAttribute("disabled", true)
    this.fieldDictation?.setDisabled(true)
  }

  enableForm() {
    this.inputTarget.disabled = false
    this.sendButtonTarget?.removeAttribute("disabled")
    this.fieldDictation?.setDisabled(this.caseMode === "read_only")
    if (window.innerWidth >= 768) {
      this.inputTarget.focus()
    }
  }

  matchesPendingPhoto(data) {
    return Boolean(this.pendingPhotoCorrelationId) &&
      data.correlation_id === this.pendingPhotoCorrelationId
  }

  // Updates the chat chrome's own locale state from a server-provided
  // response_locale (ask() JSON or a KbSync broadcast). Ignores anything else
  // (undefined, unsupported codes) so a single bad payload can't wedge the UI.
  _setLocale(candidate) {
    const normalized = String(candidate || "").toLowerCase()
    if (normalized === "en" || normalized === "es") this.localeValue = normalized
  }

  // Segmented mobile tab button states (design/v0-mobile/mobile-home-shell.tsx)
  static MOBILE_TAB_ACTIVE_CLASSES = [ "is-active", "text-[hsl(217,91%,42%)]" ]
  static MOBILE_TAB_INACTIVE_CLASSES = [ "text-[hsl(215,20%,42%)]" ]

  setupMobileTabs() {
    this.updateMobileTabUI()
    this.updateSourcesBadge()
    this._onResize = () => this.updateMobileTabUI()
    window.addEventListener("resize", this._onResize, { passive: true })
  }

  switchToArchivosTab() {
    this._activeMobileTab = "archivos"
    this.updateMobileTabUI()
  }

  switchToChatTab() {
    this._activeMobileTab = "chat"
    this.updateMobileTabUI()
  }

  updateMobileTabUI() {
    const isMobile = window.innerWidth < 768
    const showArchivos = this._activeMobileTab === "archivos"

    if (this.hasArchivosPanelTarget) {
      if (isMobile) {
        this.archivosPanelTarget.classList.toggle("hidden", !showArchivos)
      }
      // On desktop md:hidden CSS hides it regardless — no JS override needed
    }

    if (this.hasChatPanelTarget) {
      if (isMobile) {
        this.chatPanelTarget.classList.toggle("hidden", showArchivos)
      } else {
        this.chatPanelTarget.classList.remove("hidden")
      }
    }

    if (this.hasArchivosTabBtnTarget) {
      this._applyMobileTabBtnState(this.archivosTabBtnTarget, showArchivos && isMobile)
    }

    if (this.hasChatTabBtnTarget) {
      this._applyMobileTabBtnState(this.chatTabBtnTarget, !showArchivos && isMobile)
    }
  }

  _applyMobileTabBtnState(btn, active) {
    this.constructor.MOBILE_TAB_ACTIVE_CLASSES.forEach((cls) => {
      btn.classList.toggle(cls, active)
    })
    this.constructor.MOBILE_TAB_INACTIVE_CLASSES.forEach((cls) => {
      btn.classList.toggle(cls, !active)
    })
    btn.setAttribute("aria-selected", active ? "true" : "false")
  }

  updateSourcesBadge() {
    if (!this.hasSourcesBadgeTarget) return
    if (this.caseHistoryValue && this.caseFocusIds) {
      this.paintFocusBadge()
      return
    }
    if (!this._focusIds) {
      const raw = this.element.dataset.focusIds
      const ids = raw ? JSON.parse(raw) : []
      this._focusIds = new Set(ids.map(String))
    }

    // A rendered row is the check the technician can see. A selected manual
    // that is not on this page stays in the count.
    const rendered = new Map()
    this.element.querySelectorAll("[data-doc-id]").forEach((el) => {
      rendered.set(String(el.dataset.docId), el.dataset.selected === "true")
    })
    rendered.forEach((selected, id) => {
      if (selected) this._focusIds.add(id)
      else this._focusIds.delete(id)
    })

    const count = String(this._focusIds.size)
    this.sourcesBadgeTargets.forEach((badge) => {
      badge.textContent = count
      badge.style.display = "inline-flex"
      badge.setAttribute("aria-label", `${count} seleccionados`)
    })
  }

  // ── Keyboard lift (mobile only) ───────────────────────────────────────────
  // Uses the VisualViewport API to detect the on-screen keyboard and exposes
  // its height as the CSS variable --kbd-h on <html>. CSS in application.css
  // (.chat-input-stack) consumes that variable to translate the input bar up
  // and keep the textarea anchored above the keyboard. The rest of the UI
  // (KB list + chat messages) does NOT move — body height is locked to 100svh.
  setupKeyboardLift() {
    const vv = window.visualViewport
    if (!vv) return  // very old browsers — silently no-op (layout still works)

    this._onVvChange = () => {
      // Keyboard height = layout viewport bottom - visual viewport bottom.
      // Clamp at 0 so non-keyboard resizes (URL bar, rotation) don't lift.
      const layoutH = window.innerHeight
      const visualBottom = vv.height + vv.offsetTop
      const kbdH = Math.max(0, Math.round(layoutH - visualBottom))
      document.documentElement.style.setProperty("--kbd-h", `${kbdH}px`)
    }

    vv.addEventListener("resize", this._onVvChange)
    vv.addEventListener("scroll", this._onVvChange)
    this._onVvChange()
  }

  teardownKeyboardLift() {
    const vv = window.visualViewport
    if (!vv || !this._onVvChange) return
    vv.removeEventListener("resize", this._onVvChange)
    vv.removeEventListener("scroll", this._onVvChange)
    document.documentElement.style.removeProperty("--kbd-h")
    this._onVvChange = null
  }

  setCaseTitle(text) {
    this.caseTitleTargets.forEach((node) => { node.textContent = text })
  }

  showMobileCases() {
    if (window.innerWidth >= 768 || !this.hasMobileCasesTarget || !this.hasCaseWorkspaceTarget) return
    this.mobileCasesTarget.hidden = false
    this.caseWorkspaceTarget.classList.add("is-behind-cases")
    this.loadMobileCases()
  }

  showMobileWorkspace() {
    if (!this.hasCaseWorkspaceTarget) return
    this.caseWorkspaceTarget.classList.remove("is-behind-cases")
    if (this.hasMobileCasesTarget && window.innerWidth < 768) this.mobileCasesTarget.hidden = true
  }

  appendHistoryRow(list, entry, { mobile }) {
    const index = list.childElementCount
    const stripe = index % 2 === 0 ? "bg-white" : "bg-[hsl(217,91%,97%)]"
    const row = document.createElement("div")
    row.className = mobile
      ? `flex items-stretch border-b border-[hsl(215,20%,90%)] ${stripe}`
      : `flex items-stretch rounded-md ${stripe} hover:bg-[hsl(217,91%,94%)]`
    const button = document.createElement("button")
    button.type = "button"
    button.className = mobile
      ? "block min-h-[4.75rem] min-w-0 flex-1 px-4 py-3 text-left"
      : "block min-h-14 min-w-0 flex-1 rounded-md px-2 py-1.5 text-left"
    const title = document.createElement("span")
    title.className = mobile
      ? "block truncate text-base font-semibold text-[hsl(222,47%,10%)]"
      : "block truncate text-sm font-medium text-[hsl(222,47%,10%)]"
    title.textContent = entry.title || `Caso ${entry.id}`
    const when = document.createElement("time")
    when.className = mobile
      ? "mt-0.5 block text-sm tabular-nums text-[hsl(215,20%,42%)]"
      : "mt-0.5 block text-xs tabular-nums text-[hsl(215,20%,42%)]"
    when.dateTime = entry.last_activity_at || entry.opened_at || ""
    when.textContent = entry.activity_label || ""
    button.append(title, when)
    if (mobile) {
      button.addEventListener("click", () => this.openCase(entry.id))
    } else {
      button.dataset.action = "rag-chat#chooseCase"
      button.dataset.caseId = entry.id
    }
    row.append(button, this.caseReportLink(entry.id, mobile))
    list.append(row)
  }

  caseReportLink(id, mobile = false) {
    const link = document.createElement("a")
    link.href = `/field_cases/${encodeURIComponent(id)}/report`
    link.className = mobile
      ? "flex min-h-[4.75rem] min-w-[4.75rem] items-center justify-center px-3 text-[hsl(217,91%,50%)]"
      : "flex min-h-14 min-w-11 shrink-0 items-center justify-center rounded px-2 text-blue-700"
    link.setAttribute("aria-label", "Informe del caso")
    link.title = "Informe del caso"
    link.append(this.reportIcon(mobile))
    return link
  }

  reportIcon(mobile = false) {
    const svg = document.createElementNS("http://www.w3.org/2000/svg", "svg")
    svg.setAttribute("viewBox", "0 0 24 24")
    svg.setAttribute("fill", "none")
    svg.setAttribute("aria-hidden", "true")
    svg.setAttribute("class", mobile ? "h-7 w-7" : "h-6 w-6")
    const path = document.createElementNS("http://www.w3.org/2000/svg", "path")
    path.setAttribute("stroke", "currentColor")
    path.setAttribute("stroke-width", "2")
    path.setAttribute("stroke-linecap", "round")
    path.setAttribute("stroke-linejoin", "round")
    path.setAttribute("d", "M9 12h6m-6 4h6m-9 5h12a2 2 0 002-2V7a2 2 0 00-2-2h-3.5l-1-2h-3l-1 2H6a2 2 0 00-2 2v12a2 2 0 002 2z")
    svg.append(path)
    return svg
  }

  async loadMobileCases() {
    if (!this.hasMobileCaseListTarget) return
    this.mobileCaseListTarget.replaceChildren()
    try {
      const data = await this.caseRequest("/field_cases")
      if (!data.cases.length) {
        this.mobileCaseListTarget.textContent = "Aún no hay casos."
        return
      }
      for (const entry of data.cases) {
        this.appendHistoryRow(this.mobileCaseListTarget, entry, { mobile: true })
      }
    } catch {
      this.mobileCaseListTarget.textContent = "No se pudo cargar el historial."
    }
  }

  showVoiceDraft(session) {
    const mobile = window.innerWidth < 768
    const editing = session === true || Boolean(session?.editing)
    const capturing = session === true || Boolean(session?.capturing)
    const show = (capturing || (editing && mobile)) && this.hasVoiceDraftSlotTarget && this.hasVoiceDraftHomeTarget
    if (!this.hasVoiceDraftSlotTarget) return
    if (this.hasVoiceTimerTarget) {
      const timing = Boolean(session?.recording)
      this.voiceTimerTarget.hidden = !timing
      if (session?.elapsed) this.voiceTimerTarget.textContent = session.elapsed
    }
    if (show) {
      this.voiceDraftSlotTarget.hidden = false
      const mount = this.voiceDraftSlotTarget.querySelector("[data-voice-draft-mount]")
      if (mount && this.inputTarget.parentElement !== mount) mount.appendChild(this.inputTarget)
      this.inputTarget.classList.add("voice-draft-field")
      this.voiceDraftHomeTarget.hidden = true
      this.parkVoiceControls(true)
      this.parkFilePreview(true)
      if (this.hasComposerRowTarget) {
        this.composerRowTarget.classList.add("is-draft")
        this.composerRowTarget.hidden = true
      }
    } else if (this.hasVoiceDraftHomeTarget && this.inputTarget.parentElement !== this.voiceDraftHomeTarget) {
      this.voiceDraftHomeTarget.hidden = false
      this.voiceDraftHomeTarget.appendChild(this.inputTarget)
      this.inputTarget.classList.remove("voice-draft-field")
      this.parkVoiceControls(false)
      this.parkFilePreview(false)
      this.voiceDraftSlotTarget.hidden = true
      if (this.hasComposerRowTarget) {
        this.composerRowTarget.classList.remove("is-draft")
        this.composerRowTarget.hidden = false
      }
    } else {
      this.parkVoiceControls(false)
      this.parkFilePreview(false)
      this.voiceDraftSlotTarget.hidden = true
      if (this.hasComposerRowTarget) {
        this.composerRowTarget.classList.remove("is-draft")
        this.composerRowTarget.hidden = false
      }
    }
  }

  parkVoiceControls(intoCard) {
    const controls = this.voiceDraftSlotTarget.querySelector("[data-voice-draft-controls]")
    const home = intoCard ? controls : this.composerRowTarget
    if (!home) return
    if (this.hasAttachButtonTarget && this.attachButtonTarget.parentElement !== home) {
      if (intoCard) home.prepend(this.attachButtonTarget)
      else home.insertBefore(this.attachButtonTarget, this.voiceDraftHomeTarget)
    }
    if (this.hasAttachButtonTarget) this.attachButtonTarget.classList.toggle("mr-auto", intoCard)
    if (this.hasVoiceButtonTarget && this.voiceButtonTarget.parentElement !== home) home.appendChild(this.voiceButtonTarget)
    if (this.hasSendButtonTarget && this.sendButtonTarget.parentElement !== home) home.appendChild(this.sendButtonTarget)
  }

  parkFilePreview(intoCard) {
    if (!this.hasFilePreviewTarget || !this.hasInputStackTarget) return
    const preview = this.filePreviewTarget
    if (intoCard) {
      const mount = this.voiceDraftSlotTarget.querySelector("[data-voice-draft-mount]")
      if (mount && preview.parentElement !== mount.parentElement) mount.before(preview)
      return
    }
    const shell = this.inputStackTarget.querySelector(":scope > .border-t")
    if (shell && preview.parentElement !== this.inputStackTarget) this.inputStackTarget.insertBefore(preview, shell)
  }

  discardVoiceDraft() {
    this.inputTarget.value = ""
    this.fieldDictation?.reset()
  }

  openAccount() {
    if (this.hasAccountSheetTarget) this.accountSheetTarget.hidden = false
    this.refreshSpokenVoices()
  }

  closeAccount() {
    if (this.hasAccountSheetTarget) this.accountSheetTarget.hidden = true
  }

  openCitation(event) {
    const cite = event.target.closest?.(".citation")
    if (!cite || !this.element.contains(cite) || !this.hasCitationSheetTarget) return
    event.preventDefault()
    const excerpt = cite.dataset.excerpt || ""
    const source = cite.dataset.citationTitle || ""
    this.citationPassageTarget.textContent = excerpt || source || cite.getAttribute("title") || ""
    if (this.hasCitationFromTarget) this.citationFromTarget.textContent = excerpt ? source : ""
    this.citationSheetTarget.hidden = false
  }

  closeCitation() {
    if (this.hasCitationSheetTarget) this.citationSheetTarget.hidden = true
  }

  // ── Message row builder ───────────────────────────────────────────────────
  // Each message is wrapped in a flex row:
  //   user      → flex-row-reverse (avatar right, bubble left, both pushed right)
  //   assistant → flex-row (avatar left, bubble right)
  //   system    → centered, no avatar

  _buildMessageRow(type, id = null, temporary = false, waiting = false) {
    const isUser   = type === "user"
    const isSystem = type === "system"

    const row = document.createElement("div")
    row.className = `chat-row chat-row-${isUser ? "user" : isSystem ? "system" : "assistant"}`
    if (waiting) row.classList.add("chat-row-waiting")
    if (id) row.id = id
    if (temporary) row.dataset.temporary = true

    const bubble = document.createElement("div")
    bubble.className = `chat-message chat-message-${type}`

    if (isSystem) {
      row.appendChild(bubble)
      return row
    }

    const avatar = document.createElement("div")
    avatar.className = `chat-avatar ${isUser ? "chat-avatar-user" : "chat-avatar-bot"}`
    avatar.innerHTML = isUser ? this.constructor.USER_SVG : this.constructor.BOT_SVG
    if (waiting) row.append(avatar, bubble)
    else row.append(bubble, avatar)

    return row
  }

  nextMessageId() {
    this._messageSeq = (this._messageSeq || 0) + 1
    return `msg-${Date.now()}-${this._messageSeq}`
  }

  addLoadingMessage() {
    const id  = this.nextMessageId()
    const row = this._buildMessageRow("assistant", id, true, true)
    row.querySelector(".chat-message").innerHTML =
      `<div style="display:flex;flex-direction:column;gap:6px;" role="status" aria-live="polite">` +
      this.constructor.INDEXING_TYPING_DOTS_HTML +
      `</div>`
    this.messagesTarget.appendChild(row)
    this.scroll()
    return id
  }

  addMessage(text, type, temporary = false) {
    const id  = this.nextMessageId()
    const row = this._buildMessageRow(type, id, temporary)
    row.querySelector(".chat-message").textContent = text
    this.messagesTarget.appendChild(row)
    this.scroll()
    return id
  }

  addMessageHtml(html, type) {
    const row = this._buildMessageRow(type)
    row.querySelector(".chat-message").innerHTML = html
    this.messagesTarget.appendChild(row)
    this.scroll()
    return row
  }

  addImageMessage(imageSrc, text) {
    const row = this._buildMessageRow("user")
    const bubble = row.querySelector(".chat-message")
    const safeSrc = this.escapeHtml(imageSrc)
    let html = `<button type="button" data-action="click->rag-chat#openStoredImage" data-image-url="${safeSrc}" aria-label="${this.escapeHtml(this.fullImageLabel())}" style="display:block;padding:0;border:0;background:transparent;margin-bottom:4px;cursor:pointer;">` +
      `<img src="${safeSrc}" alt="" style="max-width:200px;max-height:150px;min-width:44px;min-height:44px;border-radius:8px;display:block;background:#e2e8f0;">` +
      `</button>`
    if (text) html += `<span>${this.escapeHtml(text)}</span>`
    bubble.innerHTML = html
    this.messagesTarget.appendChild(row)
    this.scroll()
  }

  fullImageLabel() {
    return this.localeValue.startsWith("en") ? "View full image" : "Ver imagen en tamaño completo"
  }

  addDocumentMessage(filename, text) {
    const row = this._buildMessageRow("user")
    const bubble = row.querySelector(".chat-message")
    let html = `<span style="font-size:12px;color:#4a5568;">📄 ${this.escapeHtml(filename)}</span>`
    if (text) html += `<br><span>${this.escapeHtml(text)}</span>`
    bubble.innerHTML = html
    this.messagesTarget.appendChild(row)
    this.scroll()
  }

  // Drops only the requested row. Upload indexing notices can remain active
  // while a separate text query is being answered.
  removeMessage(id) {
    document.getElementById(id)?.remove()
  }

  clearRetryFallbackNotice() {
    if (!this.retryNoticeId) return
    document.getElementById(this.retryNoticeId)?.remove()
    this.retryNoticeId = null
  }

  // KbSync `retrying`: update the active indexing spinner with dots + server message.
  // Every `retrying` broadcast replaces only the bubble content; dots are re-injected so
  // the animation continues. Scrolls the row into view. Fallback (no indexing bubble yet)
  // injects an equivalent dots+message assistant bubble, cleared on indexed/failed.
  _indexingWarmCopy(kind) {
    const lang = this.localeValue
    if (this.pendingUploadType === "image") {
      const photoTable = lang.startsWith("en") ? {
        ack:   "I got your photo and I'm analyzing what is directly visible.",
        nudge: "I'm still analyzing your photo — I'll show the visible details and uncertainties shortly.",
        retry: "The photo analysis is taking a little longer than usual. I'm still working on it.",
        stall: "The photo analysis is still taking a while. If nothing updates, try sending it again."
      } : {
        ack:   "Recibí tu foto y estoy analizando lo que se ve directamente.",
        nudge: "Sigo analizando tu foto — en breve te muestro los datos visibles y las incertidumbres.",
        retry: "El análisis de la foto está tardando un poco más de lo habitual. Sigo trabajando en ella.",
        stall: "El análisis de la foto sigue tardando. Si no ves novedades, intenta enviarla otra vez."
      }
      return photoTable[kind] || photoTable.retry
    }

    const table = lang.startsWith("en") ? {
      ack:   "Got your file and I'm indexing it. You can keep asking about already-indexed documents while it gets ready.",
      nudge: "Still working on your file — large documents can take a little longer in the field. You can keep asking about documents that are already indexed.",
      full:  "I already prepared the urgent pages I could match. The full manual is still indexing in the background.",
      retry: "Taking a bit longer than usual — still on your file, I'll be with you in a moment.",
      stall: "Still taking a while. If nothing updates, refresh the page — when you're back, we'll continue."
    } : {
      ack:   "Recibí tu archivo y lo estoy indexando. Puedes seguir consultando documentos ya indexados mientras queda listo.",
      nudge: "Sigo con tu archivo — los documentos grandes pueden tardar un poco más en campo. Puedes seguir preguntando sobre documentos ya indexados.",
      full:  "Ya preparé las páginas urgentes que pude asociar a tu consulta. El manual completo sigue indexándose en segundo plano.",
      retry: "Está tardando un poco más de lo habitual — sigo con tu archivo, en un momento te cuento.",
      stall: "Sigue tardando un poco. Si no ves novedades, recarga la página; cuando vuelvas, seguimos."
    }
    return table[kind] || table.retry
  }

  _queryWarmCopy(kind) {
    const lang = this.localeValue
    const table = lang.startsWith("en") ? {
      nudge: "Still working on your query — sometimes it takes a moment, especially with the connection in the field. I'll respond shortly.",
      stall: "Still taking a while. If nothing updates, refresh the page — when you're back, we'll continue."
    } : {
      nudge: "Sigo procesando tu consulta — a veces tarda un poco más por la señal en campo. En unos segundos te respondo.",
      stall: "Sigue tardando un poco. Si no ves novedades, recarga la página; cuando vuelvas, seguimos."
    }
    return table[kind] || table.nudge
  }

  updateIndexingLoadingForRetry(data) {
    const message = (data.message && data.message.trim()) || this._indexingWarmCopy("retry")

    const retryInnerHtml =
      `<div style="display:flex;flex-direction:column;gap:6px;" role="status" aria-live="polite">` +
      this.constructor.INDEXING_TYPING_DOTS_HTML +
      `<span style="font-size:13px;line-height:1.45;font-weight:500;">${this.escapeHtml(message)}</span>` +
      `</div>`

    if (this.indexingLoadingId) {
      this.clearRetryFallbackNotice()
      const row    = document.getElementById(this.indexingLoadingId)
      const bubble = row?.querySelector(".chat-message")
      if (!bubble) return

      bubble.innerHTML = retryInnerHtml
      row.scrollIntoView({ behavior: "smooth", block: "nearest" })
      this.scroll()
      return
    }

    // Fallback: no indexing bubble (race — kbSyncInProgress or late cable subscribe).
    // Reuse or create a persistent assistant bubble with the same dots+message layout.
    if (this.retryNoticeId) {
      const bubble = document.getElementById(this.retryNoticeId)?.querySelector(".chat-message")
      if (bubble) bubble.innerHTML = retryInnerHtml
    } else {
      const id  = this.nextMessageId()
      const row = this._buildMessageRow("assistant", id, false)
      row.querySelector(".chat-message").innerHTML = retryInnerHtml
      this.messagesTarget.appendChild(row)
      this.retryNoticeId = id
    }
    this.scroll()
  }

  scroll() {
    this.chatContainerTarget.scrollTop =
      this.chatContainerTarget.scrollHeight
  }

  // Opening a case shows the start of the latest answer. A pending or failed
  // tail stays at the bottom, where the spinner or the error is.
  revealLatestAnswer() {
    const last = this.messagesTarget.lastElementChild
    if (!last) return
    if (last.dataset.temporary) this.scroll()
    else this.scrollToMessageTop(last)
  }

  scrollToMessageTop(element) {
    const container = this.hasChatContainerTarget ? this.chatContainerTarget : null
    if (!container || !element) return

    const top = element.getBoundingClientRect().top - container.getBoundingClientRect().top + container.scrollTop
    container.scrollTop = top
  }

  handleKeyPress(event) {
    if (event.key === "Enter" && !event.shiftKey) {
      if (window.innerWidth < 768) return  // mobile: Enter inserts newline, send via button
      event.preventDefault()
      this.sendMessage(event)
    }
  }

  // Click on a KB doc card. The check moves immediately. The textarea stays
  // exactly as the technician typed it. A failed request restores the check.
  toggleDocSelection(event) {
    const btn = event.currentTarget
    const docId = btn.dataset.docId
    if (!docId) return

    const wasSelected = btn.dataset.selected === "true"
    if (this.caseHistoryValue) {
      if (this.caseLoading) return

      const id = this.caseId
      if (!id) {
        this.caseNoticeTarget.textContent = ""
        const ids = new Set([ ...(this.caseFocusIds || []) ].map(String))
        if (wasSelected) ids.delete(String(docId))
        else ids.add(String(docId))
        this.applyServerFocus([ ...ids ])
        return
      }
      return this.enqueueFocusMutation(async () => {
        try {
          const response = wasSelected
            ? await this.unpinManualFocus(docId, "", null, id)
            : await this.pinManualFocus(docId, "", null, "add", null, id)
          if (!response.ok) throw new Error("focus failed")
          const data = await response.json()
          if (this.caseId === id && !this.caseLoading) this.applyServerFocus(data.focus_ids)
        } catch {
          if (this.caseId === id) this.caseNoticeTarget.textContent = "No se pudo actualizar el manual fijado."
        }
      })
    }

    this._setSelectedUI(docId, !wasSelected)

    this.enqueueFocusMutation(async () => {
      try {
        const url = wasSelected ? `/pinned_documents/${docId}` : `/pinned_documents`
        const method = wasSelected ? "DELETE" : "POST"
        const body = wasSelected ? null : JSON.stringify({ kb_document_id: docId })
        const res = await fetch(url, {
          method,
          headers: this._jsonHeaders(),
          credentials: "same-origin",
          body
        })
        if (!res.ok) throw new Error(`HTTP ${res.status}`)
      } catch (err) {
        this._setSelectedUI(docId, wasSelected)
        this.refreshDocuments()
        this._focusSawFailure = true
        console.error("toggleDocSelection failed:", err)
        throw err
      }
    }).catch(() => {})
  }

  // Syncs selection state for ALL buttons with the given docId (mobile + desktop panels).
  // The rag-chat controller root spans both panels, so a doc appears twice in the DOM;
  // updating only the clicked button left the hidden duplicate stale, causing badge count = 1 after deselecting all.
  _setSelectedUI(docId, isSelected) {
    const btns = this.element.querySelectorAll(`[data-doc-id="${docId}"]`)
    btns.forEach(btn => {
      btn.dataset.selected = isSelected ? "true" : "false"
      const checkbox = btn.querySelector(".kb-doc-checkbox")
      if (isSelected) {
        btn.classList.remove("border-transparent", "bg-[hsl(215,20%,96%)]")
        btn.classList.add("border-[hsl(217,91%,50%)]", "bg-[hsl(217,91%,50%,0.06)]")
        if (checkbox) {
          checkbox.classList.remove("bg-[hsl(215,20%,88%)]")
          checkbox.classList.add("bg-[hsl(217,91%,50%)]", "text-white")
          checkbox.innerHTML = `<svg style="width:14px;height:14px;display:block;" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="3"><path stroke-linecap="round" stroke-linejoin="round" d="M5 13l4 4L19 7"/></svg>`
        }
      } else {
        btn.classList.add("border-transparent", "bg-[hsl(215,20%,96%)]")
        btn.classList.remove("border-[hsl(217,91%,50%)]", "bg-[hsl(217,91%,50%,0.06)]")
        if (checkbox) {
          checkbox.classList.add("bg-[hsl(215,20%,88%)]")
          checkbox.classList.remove("bg-[hsl(217,91%,50%)]", "text-white")
          checkbox.innerHTML = ""
        }
      }
    })
    this.updateSourcesBadge()
  }

  _jsonHeaders() {
    return {
      "Content-Type": "application/json",
      "Accept": "application/json",
      "X-CSRF-Token": document.querySelector("meta[name=csrf-token]")?.content
    }
  }

  escapeHtml(text) {
    const div = document.createElement("div")
    div.textContent = text
    return div.innerHTML
  }

  renderAssistantAnswer(data, autoSpeak = false) {
    // Prefer this specific answer's own response_locale (already applied via
    // _setLocale in sendMessage, but data may arrive from a caller — e.g. the
    // system test — that doesn't go through sendMessage) over the controller's
    // last-known chat locale.
    const lang = (String(data.response_locale || "").toLowerCase() || this.localeValue)
    const citations = Array.isArray(data.citations) ? data.citations : []
    // Fallback for when Haiku emitted <DOC_REFS> but no inline [n] citations —
    // no numbered references exist, so we show consulted document names instead.
    const consultedDocuments = !citations.length && Array.isArray(data.consulted_documents)
      ? data.consulted_documents
      : []
    const sourcesCitations = citations.length
      ? citations
      : consultedDocuments.map((name) => ({ filename: name }))

    const showSources = this.showSourcesValue
    const answerHtml  = formatAnswerForWeb(data.answer, citations, data.provenance_segments)
    const suggestionHtml = this.renderManualSuggestion(data.manual_suggestion)
    const focusHtml = this.renderFocusNotices(data)
    const resolutionHtml = this.evidenceCardsValue
      ? renderEvidenceResolution(data.resolution, this.resolutionCopyValue)
      : ""
    const sourcesHtml = showSources && sourcesCitations.length ? renderSources(sourcesCitations, lang) : ""

    const answerRow = this.addMessageHtml(answerHtml + suggestionHtml + focusHtml + resolutionHtml + sourcesHtml, "assistant")
    const listen = this.appendListenControl(answerRow, data.spoken, lang, data.playbackPath)
    if (autoSpeak) this.speakAnswer(data.spoken, lang, data.playbackPath, "automatic", listen)
    const cardsOwnSelection = this.evidenceCardsValue && hasSelectableEvidenceCards(data.resolution)
    if (!cardsOwnSelection && Array.isArray(data.quick_replies) && data.quick_replies.length) {
      this.addMessageHtml(this.renderQuickReplies(data.quick_replies), "assistant")
    }
    this.scrollToMessageTop(answerRow)
  }

  appendListenControl(row, text, lang, playbackPath) {
    if (!this.speechReady() || typeof text !== "string" || !text.trim()) return null

    const english = String(lang || "").startsWith("en")
    const button = document.createElement("button")
    button.type = "button"
    button.className = "answer-listen"
    button.dataset.action = "click->rag-chat#listenToAnswer"
    button.dataset.spoken = text
    button.dataset.spokenLang = english ? "en" : "es"
    if (playbackPath) button.dataset.playbackPath = playbackPath
    button.textContent = english ? "Listen" : "Escuchar"
    button.setAttribute("aria-pressed", "false")
    row.querySelector(".chat-message")?.append(button)
    return button
  }

  listenToAnswer(event) {
    event.preventDefault()
    const button = event.currentTarget
    if (this.playback?.button === button && !this.playback.closed) {
      this.stopPlayback("interrupted")
      return
    }
    this.speakAnswer(button.dataset.spoken || "", button.dataset.spokenLang || "es", button.dataset.playbackPath || null, "manual", button)
  }

  chooseSpokenVoice() {
    if (this.refreshingVoices) return
    const voice = this.voiceFromSelect()
    if (!voice || !writeVoiceChoice(this.voiceStorage(), voice)) return
    this.refreshSpokenVoices()
  }

  previewSpokenVoice() {
    const voice = this.voiceFromSelect()
    if (!voice) return
    this.speakAnswer(SPOKEN_PREVIEW, "es", null, "manual", null, voice)
  }

  refreshSpokenVoices() {
    if (this.refreshingVoices || !this.hasSpokenVoiceTarget || !this.speechReady()) return
    this.refreshingVoices = true
    try {
      this.fillSpokenVoices()
    } finally {
      this.refreshingVoices = false
    }
  }

  fillSpokenVoices() {

    const voices = voicesForLanguage(window.speechSynthesis.getVoices(), "es")
    this.deviceVoices = voices
    const choice = readVoiceChoice(this.voiceStorage())
    const resolved = resolveVoice(voices, "es", choice)
    const selected = voiceKey(resolved.voice)
    this.spokenVoiceTarget.replaceChildren()
    for (const voice of voices) {
      const option = document.createElement("option")
      option.value = voiceKey(voice)
      option.textContent = `${voice.name} · ${voiceLanguageLabel(voice.lang)}`
      option.selected = option.value === selected
      this.spokenVoiceTarget.append(option)
    }
    const available = voices.length > 0
    this.spokenVoiceTarget.disabled = !available
    if (this.hasSpokenVoicePreviewTarget) this.spokenVoicePreviewTarget.disabled = !available
    if (this.hasSpokenVoiceUseTarget) this.spokenVoiceUseTarget.disabled = !available
    if (!this.hasSpokenVoiceStatusTarget) return
    if (!available) {
      this.spokenVoiceStatusTarget.textContent = "Este teléfono no ofreció voces en español."
    } else if (resolved.fallback) {
      this.spokenVoiceStatusTarget.textContent = "La voz elegida ya no está en este teléfono. Se usa una voz en español."
    } else if (choice) {
      this.spokenVoiceStatusTarget.textContent = "Se escucha con la voz que elegiste en este teléfono."
    } else {
      this.spokenVoiceStatusTarget.textContent = "Todavía no eliges una voz. Si hay español de Chile, se ofrece primero."
    }
  }

  speechReady() {
    const synthesis = window.speechSynthesis
    return Boolean(synthesis && typeof synthesis.speak === "function" && typeof window.SpeechSynthesisUtterance === "function")
  }

  voiceStorage() {
    try { return window.localStorage } catch { return null }
  }

  voiceFromSelect() {
    if (!this.hasSpokenVoiceTarget) return null
    const key = this.spokenVoiceTarget.value
    return (this.deviceVoices || []).find((voice) => voiceKey(voice) === key) || null
  }

  listenLabel(button, playing) {
    if (!button) return
    const english = button.dataset.spokenLang === "en"
    button.textContent = playing ? (english ? "Stop" : "Detener") : (english ? "Listen" : "Escuchar")
    button.setAttribute("aria-pressed", playing ? "true" : "false")
  }

  // The labels already spelled aloud in the open case, kept while it is open.
  heardLabels() {
    const id = this.caseId || ""
    if (!this.spelledLabels || this.spelledLabels.id !== id) this.spelledLabels = { id, labels: new Set() }
    return this.spelledLabels.labels
  }

  noteLabels(text) {
    if (typeof text !== "string" || !text) return
    const labels = this.heardLabels()
    for (const label of spokenLabels(text, this.localeValue || "es")) labels.add(label)
  }

  // One playback owns the synthesizer. A later read cancels the previous one.
  // The whole answer, including the pause before its question, reports a
  // single start and a single terminal event.
  speakAnswer(text, lang, playbackPath, trigger = "automatic", button = null, voiceOverride = null) {
    if (typeof text !== "string" || !text.trim() || !this.speechReady()) return
    // An answer read on its own turn does not spell again a label this case
    // already spelled; a read the technician asks for spells it once more.
    const segments = playbackSegments(text, lang, trigger === "automatic" ? this.heardLabels() : null)
    if (!segments.length) return

    const canceled = this.stopPlayback("interrupted")
    const language = String(lang || "").startsWith("en") ? "en" : "es"
    const playbackId = playbackPath && window.crypto?.randomUUID?.()
    let opened = false
    let reportedTerminal = false
    const report = (state) => {
      if (!playbackId || reportedTerminal) return
      if (state === "started") {
        if (opened) return
        opened = true
      } else {
        reportedTerminal = true
      }
      fetch(playbackPath, {
        method: "POST", credentials: "same-origin", keepalive: true,
        headers: { "Content-Type": "application/json", "X-CSRF-Token": document.querySelector("meta[name=csrf-token]")?.content },
        body: JSON.stringify({ playback_id: playbackId, trigger, status: state })
      }).catch(() => {})
    }
    const playback = {
      segments, button, voice: voiceOverride, language, report, closed: false,
      timer: null, keepAlive: null, waitedForVoices: false
    }
    this.playback = playback
    if (button) this.listenLabel(button, true)
    const start = () => this.speakSegment(playback, 0)
    if (canceled) playback.timer = setTimeout(start, 60)
    else start()
  }

  speakSegment(playback, index) {
    if (this.playback !== playback || playback.closed) return
    const segment = playback.segments[index]
    if (!segment) return this.finishPlayback(playback, "ended")

    const synthesis = window.speechSynthesis
    const voices = synthesis.getVoices()
    if (!voices.length && !playback.waitedForVoices && !playback.voice) {
      playback.waitedForVoices = true
      const proceed = () => {
        synthesis.removeEventListener("voiceschanged", proceed)
        if (this.playback !== playback || playback.closed) return
        clearTimeout(playback.timer)
        this.speakSegment(playback, index)
      }
      synthesis.addEventListener("voiceschanged", proceed)
      playback.timer = setTimeout(proceed, 700)
      return
    }

    try {
      const utterance = new window.SpeechSynthesisUtterance(segment.text)
      const choice = playback.voice ? null : readVoiceChoice(this.voiceStorage())
      const resolved = playback.voice
        ? { voice: playback.voice }
        : resolveVoice(voices, playback.language, choice)
      if (!matchesLanguage(resolved.voice, playback.language)) {
        this.finishPlayback(playback, "unavailable")
        return
      }
      utterance.voice = resolved.voice
      utterance.lang = resolved.voice.lang
      utterance.onstart = () => {
        if (this.playback !== playback || playback.closed) return
        playback.report("started")
        this.armSpeechKeepAlive(playback)
      }
      utterance.onend = () => {
        if (this.playback !== playback || playback.closed) return
        const next = playback.segments[index + 1]
        if (segment.role === "body" && next?.role === "question") {
          playback.timer = setTimeout(() => this.speakSegment(playback, index + 1), QUESTION_PAUSE_MS)
        } else {
          this.speakSegment(playback, index + 1)
        }
      }
      utterance.onerror = (event) => {
        if (this.playback !== playback || playback.closed) return
        const canceled = event.error === "canceled" || event.error === "interrupted"
        this.finishPlayback(playback, canceled ? "interrupted" : "error")
      }
      synthesis.speak(utterance)
    } catch {
      this.finishPlayback(playback, "error")
    }
  }

  armSpeechKeepAlive(playback) {
    const ios = /iPhone|iPad|iPod/.test(navigator.userAgent) || (navigator.platform === "MacIntel" && navigator.maxTouchPoints > 1)
    if (!ios || playback.keepAlive) return
    playback.keepAlive = setInterval(() => {
      const synthesis = window.speechSynthesis
      if (this.playback !== playback || playback.closed || !synthesis?.speaking) return
      synthesis.pause()
      synthesis.resume()
    }, 10000)
  }

  stopPlayback(status) {
    const current = this.playback
    const synthesis = window.speechSynthesis
    if (!current) {
      synthesis?.cancel()
      return false
    }
    this.playback = null
    clearTimeout(current.timer)
    clearInterval(current.keepAlive)
    const already = current.closed
    current.closed = true
    if (current.button) this.listenLabel(current.button, false)
    synthesis?.cancel()
    if (!already) current.report(status)
    return true
  }

  finishPlayback(playback, status) {
    if (!playback || playback.closed || this.playback !== playback) return
    playback.closed = true
    clearTimeout(playback.timer)
    clearInterval(playback.keepAlive)
    if (this.playback === playback) this.playback = null
    if (playback.button) this.listenLabel(playback.button, false)
    playback.report(status)
  }

  // The card does not choose a tie and does not pin by itself.
  // A button confirms the exact row the server already bound.
  renderManualSuggestion(suggestion) {
    if (!suggestion || typeof suggestion !== "object") return ""

    const cards = Array.isArray(suggestion.cards) ? suggestion.cards.slice(0, 3) : []
    if (!cards.length) {
      if (!suggestion.message) return ""
      return `<p class="manual-suggestion-empty mt-3 text-sm leading-5 text-[hsl(215,16%,35%)]" role="status">${this.escapeHtml(suggestion.message)}</p>`
    }

    const actionLabel = suggestion.focus_action || "Usar este manual"
    const clearLabel = suggestion.focus_clear || "Quitar foco"
    const focusedStatus = suggestion.focus_status || "Manual enfocado"
    const invalidStatus = suggestion.focus_invalid || "No pude seleccionar este manual."
    const episodeId = suggestion.episode_id || ""
    const articles = cards.map((card) => {
      const label = card.action_label || actionLabel
      return this.renderManualCard(card, suggestion.correlation_id, label, clearLabel, focusedStatus, episodeId)
    }).join("")
    const tie = suggestion.tie_at_top === true ? "true" : "false"
    const replayFailed = suggestion.replay_failed || "El manual quedó seleccionado. No pude volver a consultar. Podés reintentar."
    const replayReused = suggestion.replay_reused || "Esa consulta ya se respondió con estos manuales."
    return `<section class="manual-suggestion mt-3 flex flex-col gap-2" aria-label="Sugerencias de manual" data-tie-at-top="${tie}" data-selected="none" data-focus-action="${this.escapeAttribute(actionLabel)}" data-focus-clear="${this.escapeAttribute(clearLabel)}" data-focus-status="${this.escapeAttribute(focusedStatus)}" data-focus-invalid="${this.escapeAttribute(invalidStatus)}" data-replay-failed="${this.escapeAttribute(replayFailed)}" data-replay-reused="${this.escapeAttribute(replayReused)}">${articles}</section>`
  }

  renderManualCard(card, correlationId, actionLabel, clearLabel, focusedStatus, episodeId) {
    const name = this.escapeHtml(card.display_name || "")
    const text = this.escapeHtml(card.text || "")
    const provenance = this.escapeHtml(card.provenance || "")
    const actionable = card.kb_document_id != null && card.kb_document_id !== "" && card.document_uid
    const focused = this.caseHistoryValue
      ? this.caseFocusIds.has(String(card.kb_document_id))
      : card.focused === true
    const action = actionable ? this.renderManualFocusButton(card, correlationId, focused, actionLabel, clearLabel, focusedStatus, episodeId) : ""
    return `<article class="rounded-xl border border-[hsl(215,20%,88%)] bg-[hsl(215,20%,97%)] px-4 py-3" data-focus-card-name="${this.escapeAttribute(card.display_name || "")}" data-suggestion-label="${this.escapeAttribute(card.label || "")}" data-suggestion-scope="${this.escapeAttribute(card.knowledge_scope || "")}" data-focused="${focused ? "true" : "false"}">
        <p class="text-sm font-medium leading-5 text-[hsl(215,25%,16%)]">${name}</p>
        <p class="mt-1 text-sm leading-5 text-[hsl(215,16%,32%)]">${text}</p>
        <p class="mt-1 text-xs leading-4 text-[hsl(215,12%,42%)]">${provenance}</p>
        ${action}
      </article>`
  }

  renderManualFocusButton(card, correlationId, focused, actionLabel, clearLabel, focusedStatus, episodeId) {
    const label = focused ? clearLabel : actionLabel
    const status = focused ? focusedStatus : ""
    const episodeAttribute = episodeId
      ? ` data-episode-id="${this.escapeAttribute(String(episodeId))}"`
      : ""
    return `<button type="button"
        class="manual-focus-action mt-3 min-h-11 w-full rounded-xl border border-[hsl(217,91%,50%)] bg-white px-4 py-2.5 text-left text-sm font-medium text-[hsl(217,91%,42%)] active:bg-[hsl(217,91%,95%)]"
        data-action="click->rag-chat#confirmManualFocus"
        data-kb-document-id="${this.escapeAttribute(String(card.kb_document_id))}"
        data-document-uid="${this.escapeAttribute(card.document_uid || "")}"
        data-correlation-id="${this.escapeAttribute(correlationId || "")}"
        data-focus-mode="${this.escapeAttribute(card.action || "add")}"${episodeAttribute}
        data-focused="${focused ? "true" : "false"}"
        aria-pressed="${focused ? "true" : "false"}">${this.escapeHtml(label)}</button>
      <p class="manual-focus-status mt-2 text-sm leading-5 text-[hsl(215,16%,32%)]" role="status">${this.escapeHtml(status)}</p>`
  }

  renderFocusNotices(data) {
    if (!data || typeof data !== "object") return ""

    const parts = []
    const pin = data.pin_conflict && data.pin_conflict.message
    const identity = data.identity_conflict && data.identity_conflict.message
    if (pin) {
      parts.push(`<p class="pin-conflict mt-3 text-sm leading-5 text-[hsl(215,16%,32%)]" role="status">${this.escapeHtml(pin)}</p>`)
    }
    if (identity) {
      parts.push(`<p class="identity-conflict mt-3 text-sm leading-5 text-[hsl(215,16%,32%)]" role="status">${this.escapeHtml(identity)}</p>`)
    }
    return parts.join("")
  }

  async confirmManualFocus(event) {
    const button = event.currentTarget
    const article = button.closest("article")
    const section = button.closest("section")
    const docId = button.dataset.kbDocumentId
    const uid = button.dataset.documentUid
    if (!docId || !uid || button.disabled) return

    const focused = button.dataset.focused === "true"
    const caseId = this.caseId
    if (this.caseHistoryValue && (!caseId || this.caseLoading)) return
    const replayOnly = button.dataset.replayOnly === "true"
    button.disabled = true
    this.enqueueFocusMutation(async () => {
      try {
        const correlation = button.dataset.correlationId
        if (replayOnly) {
          await this.replayFocusedQuestion(button, article, section, correlation)
          return
        }
        const response = focused
          ? await this.unpinManualFocus(docId, uid, correlation, caseId)
          : await this.pinManualFocus(docId, uid, correlation, button.dataset.focusMode || "add", button.dataset.episodeId, caseId)
        const payload = await response.json().catch(() => ({}))
        if (caseId && (caseId !== this.caseId || this.caseLoading)) return
        if (!response.ok) {
          this.setManualFocusStatus(article, payload.error || section?.dataset.focusInvalid || "No pude seleccionar este manual.")
          this._focusSawFailure = true
          throw new Error("focus failed")
        }
        if (Array.isArray(payload.focus_ids)) this.applyServerFocus(payload.focus_ids)
        else this._setSelectedUI(docId, !focused)
        if (!focused && payload.replay && correlation) {
          await this.replayFocusedQuestion(button, article, section, correlation)
          return
        }
        this.setManualFocusState(button, article, section, focused ? false : true, payload.message)
      } catch (error) {
        if (error?.message !== "focus failed") {
          this.setManualFocusStatus(article, section?.dataset.focusInvalid || "No pude seleccionar este manual.")
          this._focusSawFailure = true
        }
        throw error
      } finally {
        if (button.dataset.replayOnly !== "true" && button.dataset.replayDone !== "true") button.disabled = false
      }
    }).catch(() => {})
  }

  applyServerFocus(ids) {
    const selectedIds = new Set(ids.map(String))
    if (this.caseHistoryValue) this.caseFocusIds = selectedIds
    this._focusIds = new Set(selectedIds)
    this.element.querySelectorAll("[data-doc-id]").forEach((el) => {
      const selected = selectedIds.has(String(el.dataset.docId))
      if ((el.dataset.selected === "true") !== selected) this._setSelectedUI(el.dataset.docId, selected)
    })
    this._focusIds = selectedIds
    this.paintFocusBadge()
  }

  clearCaseFocus() {
    const id = this.caseId
    if (this.caseLoading || this.casePending || this.caseSends.has(id)) return
    if (!id) {
      this.applyServerFocus([])
      return
    }

    this.caseFocusClearTarget.disabled = true
    return this.enqueueFocusMutation(async () => {
      try {
        const data = await this.caseRequest(`/field_cases/${id}/clear_document_focus`, {})
        if (this.caseId === id && !this.caseLoading) this.applyServerFocus(data.focus_ids)
      } catch {
        if (this.caseId === id) {
          this.caseNoticeTarget.textContent = this.caseFocusClearTarget.dataset.error
          this._focusSawFailure = true
        }
      }
    }).finally(() => this.paintCaseFocus())
  }

  paintCaseFocus() {
    if (!this.hasCaseFocusScopeTarget || !this.caseFocusIds) return

    const cards = this.messagesTarget.querySelectorAll(".manual-focus-action")
    const count = this.caseFocusIds.size
    const { select, add } = this.caseFocusScopeTarget.dataset
    let name
    cards.forEach((button) => {
      const selected = this.caseFocusIds.has(button.dataset.kbDocumentId)
      const article = button.closest("article")
      if (selected) name = article.dataset.focusCardName || name
      if (selected !== (button.dataset.focused === "true")) {
        this.setManualFocusState(button, article, button.closest("section"), selected)
      }
      if (!selected && button.dataset.replayOnly !== "true") {
        button.textContent = count && button.dataset.focusMode === "add" ? add : select
      }
    })

    this.caseFocusScopeTarget.hidden = count === 0
    this.caseFocusClearTarget.disabled = this.caseLoading || Boolean(this.casePending) || this.caseSends.has(this.caseId)
    if (!count) return

    const { one, oneUnnamed, many } = this.caseFocusSummaryTarget.dataset
    if (count === 1) {
      const id = Array.from(this.caseFocusIds)[0]
      name ||= this.element.querySelector(`[data-doc-id="${CSS.escape(id)}"]`)?.dataset.docName
      this.caseFocusSummaryTarget.textContent = name ? one.replace("%{name}", () => name) : oneUnnamed
    } else {
      this.caseFocusSummaryTarget.textContent = many.replace("%{count}", count)
    }
  }

  paintFocusBadge() {
    this.paintCaseFocus()
    if (!this.hasSourcesBadgeTarget) return
    const count = String(this._focusIds ? this._focusIds.size : 0)
    this.sourcesBadgeTargets.forEach((badge) => {
      badge.textContent = count
      badge.style.display = "inline-flex"
      badge.setAttribute("aria-label", `${count} seleccionados`)
    })
  }

  async replayFocusedQuestion(button, article, section, correlation) {
    const response = await fetch("/rag/ask", {
      method: "POST",
      headers: this._jsonHeaders(),
      credentials: "same-origin",
      body: JSON.stringify({ replay_correlation_id: correlation })
    })
    const data = await response.json().catch(() => ({}))
    if (!response.ok) {
      this.setManualFocusStatus(article, data.message || section?.dataset.replayFailed)
      button.dataset.replayOnly = "true"
      button.textContent = "Reintentar"
      button.disabled = false
      return
    }
    if (data.reused) {
      this.setManualFocusStatus(article, data.message || section?.dataset.replayReused)
      button.dataset.replayDone = "true"
      button.disabled = true
      return
    }
    this.renderAssistantAnswer(data)
    this.setManualFocusStatus(article, section?.dataset.focusStatus || "")
    button.dataset.replayDone = "true"
    button.disabled = true
  }

  pinManualFocus(docId, uid, correlationId, focusMode, episodeId, caseId) {
    const body = { kb_document_id: docId, document_uid: uid, focus_mode: focusMode || "add" }
    if (correlationId) body.correlation_id = correlationId
    if (episodeId) body.episode_id = episodeId
    if (caseId) body.field_case_id = caseId
    return fetch("/pinned_documents", {
      method: "POST",
      headers: this._jsonHeaders(),
      credentials: "same-origin",
      body: JSON.stringify(body)
    })
  }

  unpinManualFocus(docId, uid, correlationId, caseId) {
    const params = new URLSearchParams({ document_uid: uid })
    if (correlationId) params.set("correlation_id", correlationId)
    if (caseId) params.set("field_case_id", caseId)
    return fetch(`/pinned_documents/${encodeURIComponent(docId)}?${params}`, {
      method: "DELETE",
      headers: this._jsonHeaders(),
      credentials: "same-origin"
    })
  }

  setManualFocusState(button, article, section, focused, message) {
    const action = focused
      ? (section?.dataset.focusClear || "Quitar foco")
      : (section?.dataset.focusAction || "Usar este manual")
    const status = message || (focused ? (section?.dataset.focusStatus || "Manual enfocado") : "")
    button.dataset.focused = focused ? "true" : "false"
    button.setAttribute("aria-pressed", focused ? "true" : "false")
    button.textContent = action
    if (article) article.dataset.focused = focused ? "true" : "false"
    this.setManualFocusStatus(article, status)
  }

  setManualFocusStatus(article, message) {
    const status = article?.querySelector(".manual-focus-status")
    if (status) status.textContent = message || ""
  }

  renderQuickReplies(replies, ariaLabel = "Opciones de placa") {
    const buttons = replies.slice(0, 4).map((reply) => {
      const label = typeof reply === "string" ? reply : reply.label
      const query = typeof reply === "string" ? reply : reply.query
      const safeLabel = this.escapeHtml(label || "")
      const safeQuery = this.escapeAttribute(query || label || "")
      return `<button type="button"
                data-action="click->rag-chat#sendQuickReply"
                data-query="${safeQuery}"
                class="min-h-11 w-full rounded-xl border border-[hsl(217,91%,50%)] bg-white px-4 py-2.5 text-left text-sm font-medium text-[hsl(217,91%,42%)] active:bg-[hsl(217,91%,95%)]">
                ${safeLabel}
              </button>`
    }).join("")
    return `<div class="flex w-full flex-col gap-2" aria-label="${this.escapeAttribute(ariaLabel)}">${buttons}</div>`
  }

  escapeAttribute(text) {
    return this.escapeHtml(text)
      .replace(/"/g, "&quot;")
      .replace(/'/g, "&#39;")
      .replace(/\n/g, "&#10;")
  }

  sendQuickReply(event) {
    const query = event.currentTarget.dataset.query
    if (!query) return

    this.fieldDictation?.reset()
    this.inputTarget.value = query
    this.sendMessage({ preventDefault() {} })
  }

  // ── Immediate acknowledgment in the loading bubble ────────────────────────
  // Updates the dots bubble with a warm first line so the technician sees
  // human company from the very first second, not just a spinner.
  setIndexingLoadingAcknowledgment(text) {
    if (!this.indexingLoadingId) return
    const row    = document.getElementById(this.indexingLoadingId)
    const bubble = row?.querySelector(".chat-message")
    if (!bubble) return
    delete row.dataset.temporary
    bubble.innerHTML =
      `<div style="display:flex;flex-direction:column;gap:6px;" role="status" aria-live="polite">` +
      this.constructor.INDEXING_TYPING_DOTS_HTML +
      `<span style="font-size:13px;line-height:1.45;">${this.escapeHtml(text)}</span>` +
      `</div>`
  }

  // ── 15-second nudge — still waiting, stay calm ────────────────────────────
  startIndexingNudgeTimer() {
    this.clearIndexingNudgeTimer()
    this.indexingNudgeTimer = setTimeout(() => {
      if (!this.kbSyncInProgress) return
      this.setIndexingLoadingAcknowledgment(this._indexingWarmCopy("nudge"))
    }, this.constructor.INDEXING_NUDGE_MS)
  }

  clearIndexingNudgeTimer() {
    if (this.indexingNudgeTimer) {
      clearTimeout(this.indexingNudgeTimer)
      this.indexingNudgeTimer = null
    }
  }

  // ── Stall notice while waiting for KbSync `indexed` broadcast ─────────────
  // Backend ingestion can run for a while on large documents: S3 upload, sync
  // page parsing, Bedrock ingestion poll, and metadata enrichment. If the
  // WebSocket dropped mid-flight (Solid Cable does not replay), the dots
  // animation hangs forever until the user reloads. This timer surfaces a
  // recovery hint after the normal long-document window.
  startIndexingStallTimer() {
    this.clearIndexingStallTimer()
    this.indexingStallTimer = setTimeout(() => {
      if (this.pendingUploadType === "document") this.releaseDocumentPinWait()
      this.indexingStallNoticeId = this.addMessage(
        this._indexingWarmCopy("stall"),
        "assistant",
        true  // temporary: removed alongside other temp rows on next removeMessage()
      )
    }, this.constructor.INDEXING_STALL_MS)
  }

  clearIndexingStallTimer() {
    if (this.indexingStallTimer) {
      clearTimeout(this.indexingStallTimer)
      this.indexingStallTimer = null
    }
    if (this.indexingStallNoticeId) {
      document.getElementById(this.indexingStallNoticeId)?.remove()
      this.indexingStallNoticeId = null
    }
  }

  startQueryWaitTimers(loadingId) {
    this.clearQueryNudgeTimer()
    this.clearQueryStallTimer()
    this.queryNudgeTimer = setTimeout(() => {
      if (!document.getElementById(loadingId)) return
      const row    = document.getElementById(loadingId)
      const bubble = row?.querySelector(".chat-message")
      if (!bubble) return
      bubble.innerHTML =
        `<div style="display:flex;flex-direction:column;gap:6px;" role="status" aria-live="polite">` +
        this.constructor.INDEXING_TYPING_DOTS_HTML +
        `<span style="font-size:13px;line-height:1.45;">${this.escapeHtml(this._queryWarmCopy("nudge"))}</span>` +
        `</div>`
    }, this.constructor.CHAT_WARM_NUDGE_MS)

    this.queryStallTimer = setTimeout(() => {
      if (!document.getElementById(loadingId)) return
      this.queryStallNoticeId = this.addMessage(this._queryWarmCopy("stall"), "assistant", true)
    }, this.constructor.CHAT_STALL_HINT_MS)
  }

  clearQueryNudgeTimer() {
    if (this.queryNudgeTimer) {
      clearTimeout(this.queryNudgeTimer)
      this.queryNudgeTimer = null
    }
  }

  clearQueryStallTimer() {
    if (this.queryStallTimer) {
      clearTimeout(this.queryStallTimer)
      this.queryStallTimer = null
    }
    if (this.queryStallNoticeId) {
      document.getElementById(this.queryStallNoticeId)?.remove()
      this.queryStallNoticeId = null
    }
  }

  addIndexedMessage(data) {
    const row = this._buildMessageRow("assistant")
    const bubble = row.querySelector(".chat-message")

    const canonical     = data.canonical_name || (data.filenames && data.filenames[0]) || "Documento"
    const aliases       = Array.isArray(data.aliases) && data.aliases.length ? data.aliases : null
    const partialPages  = Array.isArray(data.partial_pages) ? data.partial_pages.filter(p => p != null) : []
    const selectedPages = Array.isArray(data.selected_pages) ? data.selected_pages.filter(p => p != null) : []
    const isUrgentPages = data.processing_scope === "urgent_pages"
    const lang          = this.localeValue
    const readyLine     = isUrgentPages
      ? (lang.startsWith("en")
        ? "Urgent pages are ready. The full manual is still indexing."
        : "Páginas urgentes listas. El manual completo sigue indexándose.")
      : lang.startsWith("en")
      ? "Ready — you can ask me anything about this."
      : "Listo, ya puedes preguntarme lo que necesites sobre esto."

    let html = `<div style="font-weight:600;">${this.escapeHtml(canonical)}</div>`
    if (isUrgentPages && selectedPages.length > 0) {
      const pagesText = lang.startsWith("en")
        ? `Pages now available: ${selectedPages.join(", ")}`
        : `Páginas disponibles ahora: ${selectedPages.join(", ")}`
      html += `<div style="margin-top:4px;color:#4a5568;font-size:13px;">${this.escapeHtml(pagesText)}</div>`
    }
    if (aliases) {
      const pills = aliases.map(a =>
        `<span style="display:inline-block;background:#e2e8f0;border-radius:9999px;padding:1px 8px;font-size:11px;margin:2px 2px 0 0;color:#4a5568;">${this.escapeHtml(a)}</span>`
      ).join("")
      html += `<div style="margin-top:4px;">${pills}</div>`
    }
    html += `<div style="margin-top:6px;">${this.escapeHtml(readyLine)}</div>`

    if (partialPages.length > 0) {
      const warningText = lang.startsWith("en")
        ? `⚠️ Pages ${partialPages.join(", ")} could not be fully extracted. Re-upload the file to reprocess them.`
        : `⚠️ Las páginas ${partialPages.join(", ")} no se procesaron completamente. Vuelve a subir el archivo para reprocesarlas.`
      html += `<div style="margin-top:6px;color:#b45309;font-size:13px;">${this.escapeHtml(warningText)}</div>`
    }

    bubble.innerHTML = html
    this.messagesTarget.appendChild(row)
    this.scrollToMessageTop(row)
  }

  // Photo without a question: the vision reading in prose, the invitation to
  // ask, and the photo button. Metadata (UNKNOWN, aliases) is not shown.
  addImageSummaryMessage(data) {
    const row = this._buildMessageRow("assistant")
    const bubble = row.querySelector(".chat-message")
    const lang = this.localeValue

    const canonical = String(data.canonical_name || "").trim()
    const inviteFallback = lang.startsWith("en")
      ? "Tell me what you need — you can ask in just a word or two, that\u2019s fine."
      : "Cu\u00e9ntame qu\u00e9 necesitas, puedo ayudarte aunque me preguntes con pocas palabras."
    const invite = (data.companion_offer && data.companion_offer.trim())
      ? data.companion_offer.trim()
      : inviteFallback

    let html = ""
    if (canonical && canonical.toUpperCase() !== "UNKNOWN") {
      html += `<div style="font-weight:600;">${this.escapeHtml(canonical)}</div>`
    }
    if (data.summary) {
      html += `<div style="margin-top:10px;line-height:1.55;">${formatAnswerForWeb(data.summary)}</div>`
    }
    html += `<div style="margin-top:10px;color:#4a5568;">${this.escapeHtml(invite)}</div>`
    html += this._photoReuseRowHtml(data)

    bubble.innerHTML = html
    this.messagesTarget.appendChild(row)
    this.scrollToMessageTop(row)
  }

  // Photo with a question: the single answer of the turn (CG-D19). The photo
  // reading opens the prose the backend generated; there is no separate card.
  // `visual_summary` arrives only when the manuals could not be consulted.
  addPhotoQuestionAnswer(data) {
    const lang = this.localeValue
    const citations = Array.isArray(data.citations) ? data.citations : []
    let html = ""
    if (data.visual_summary) {
      html += `<div data-photo-visual-summary style="line-height:1.55;margin-bottom:10px;">${formatAnswerForWeb(data.visual_summary)}</div>`
    }
    html += `<div style="line-height:1.55;">${formatAnswerForWeb(data.answer, citations, data.provenance_segments)}</div>`
    if (this.showSourcesValue && citations.length) html += renderSources(citations, lang)
    html += this._photoReuseRowHtml(data)
    this.addMessageHtml(html, "assistant")
  }

  // Thumbnail plus the "ask about this photo" button, shared by both photo
  // bubbles. Empty when the photo was not persisted.
  _photoReuseRowHtml(data) {
    if (!data.field_photo_id) return ""

    const lang = this.localeValue
    const reuseLabel = lang.startsWith("en") ? "Ask about this photo" : "Preguntar sobre esta foto"
    const photoUrl = `/field_photos/${encodeURIComponent(data.field_photo_id)}`
    const thumb = data.thumbnail_url
      ? `<button type="button" data-action="click->rag-chat#openStoredImage" data-image-url="${photoUrl}" aria-label="${this.escapeHtml(this.fullImageLabel())}"
            style="display:flex;height:44px;width:44px;flex-shrink:0;align-items:center;justify-content:center;border-radius:10px;overflow:hidden;background:#e2e8f0;padding:0;border:0;cursor:pointer;">
            <img src="${this.escapeHtml(data.thumbnail_url)}" alt="" style="height:100%;width:100%;object-fit:cover;">
          </button>`
      : ""
    return `<div style="margin-top:12px;display:flex;align-items:center;gap:10px;">` +
      thumb +
      `<button type="button"
                data-action="click->rag-chat#reuseFieldPhoto"
                data-field-photo-id="${this.escapeHtml(String(data.field_photo_id))}"
                style="min-height:44px;flex:1;border-radius:10px;border:2px solid #2b6cb0;background:#ffffff;color:#2b6cb0;font-weight:600;font-size:13px;padding:0 14px;">
                ${this.escapeHtml(reuseLabel)}
              </button>` +
      `</div>`
  }

  // Attaches the last analyzed field photo to the next question so a
  // technician can re-ask without re-uploading. Zero bytes leave the device;
  // the backend rehydrates from field_photos/ storage when needed.
  reuseFieldPhoto(event) {
    this.pendingFieldPhotoId = event.currentTarget.dataset.fieldPhotoId
    const lang = this.localeValue
    const attachedLabel = lang.startsWith("en") ? "Photo attached — ask your question" : "Foto adjunta — escribe tu pregunta"
    this.inputTarget.placeholder = attachedLabel
    this.inputTarget.focus()
  }

  async refreshDocuments() {
    if (window.location.pathname !== '/' && window.location.pathname !== '/home') return

    try {
      const documentsUrl = new URL("/home/documents", location.origin)
      if (this.caseHistoryValue && this.caseId) documentsUrl.searchParams.set("caso", this.caseId)
      const response = await fetch(documentsUrl, {
        method: 'GET',
        headers: {
          'Accept': 'text/vnd.turbo-stream.html',
          'X-CSRF-Token': document.querySelector('meta[name=csrf-token]')?.content
        },
        credentials: 'same-origin'
      })
      if (!response.ok) return

      const html = await response.text()
      const parser = new DOMParser()
      const doc = parser.parseFromString(html, 'text/html')
      const streams = doc.querySelectorAll('turbo-stream')
      streams.forEach(stream => {
        const clone = stream.cloneNode(true)
        document.body.appendChild(clone)
        setTimeout(() => clone.remove(), 100)
      })

      requestAnimationFrame(() => {
        this.hasArchivosPanelTarget && this.archivosPanelTarget.scrollTo({ top: 0 })
        document
          .querySelector("#kb-docs-desktop-items")
          ?.closest(".overflow-y-auto")
          ?.scrollTo({ top: 0 })
        this.updateSourcesBadge()
      })
    } catch (error) {
      console.error('Error refreshing documents:', error)
    }
  }

}
