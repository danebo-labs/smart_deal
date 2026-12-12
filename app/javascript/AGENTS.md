# JavaScript Rules

## Frontend Architecture

* Prefer Stimulus controllers over custom framework patterns.
* Prefer Turbo behavior over client-side routing.
* Avoid SPA-like state management.
* Avoid unnecessary frontend state.
* Keep JavaScript small, focused, and deterministic.

## UX And Performance

* Optimize for mobile-first interaction.
* Keep perceived responsiveness high.
* Avoid polling unless necessary.
* Avoid unnecessary Turbo broadcasts.
* Design for low light, gloves, unreliable connectivity, and small screens.

## Voice Playback

Spoken answers use the browser's `speechSynthesis` (`app/javascript/rag/spoken_voice.js`,
`controllers/rag_chat_controller.js`). There is no server TTS.

* A label (fault code, terminal, mixed letters and digits) is spelled the
  first time in a case and said short afterwards. Labels the technician
  dictated, or the case already showed, are said short from the first answer.
* A long mixed label (for example a drive model) is one label, not several.
* A sigla with the shape of a word is said as a word once heard.
* Measures are said as quantities («24 voltios»), not spelled.
* Voice quality and gender depend on the device's voices. The app prefers a
  natural woman's voice and offers a selector; do not promise more.
* Rules are general over the text's shape; no list of brands or codes.

