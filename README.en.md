# Talk2U

Talk2U is a Flutter and Rust character chat application. Conversations, character profiles, memories, and knowledge are stored locally. Replies can come from a configured online LLM or from the on-device Qwen model on Android. Android speech is app-managed: sherpa-onnx SenseVoice INT8 provides STT and MOSS-TTS-Nano provides TTS through Qualcomm QNN HTP.

This document describes the implemented behavior and its verification boundary. It does not claim that proprietary accelerators or third-party services work without their licensed runtime, device driver, model support, credentials, and real-device validation. See [README.md](README.md) for the full Chinese guide.

[简体中文](README.md) · [Build requirements](#build-requirements) · [Hardware and models](docs/on_device_llm.md)

| Default companion in chat | DeepSeek on stage |
| :---: | :---: |
| <img src="docs/previews/plk110-xuwei.png" width="240" alt="Mao playing a Xu Wei song, with its title and artist displayed"> | <img src="docs/previews/plk110-deepseek-stage.png" width="240" alt="DeepSeek's full-length expression preview in the PLK110 test app"> |

Both screenshots were captured on a PLK110. The chat menu lets you switch avatars, expand the stage and open the Android live wallpaper preview. DeepSeek also has a separate character profile and conversation.

## Using a companion

- **Chat and speech.** The default companion is 大肥鱼. Replies can include text faces and bundled stickers. Spoken replies use the dialogue at 1.18× speed and can start synthesis at the first clause. Online tracks are checked against the catalog duration before playback.
- **Speakerphone calls.** Capture pauses during replies, songs and music playback by default and resumes afterwards. Tapping the avatar keeps the audio playing. To interrupt a spoken reply by voice, enable the option in chat settings before starting the next call. This requires an active Android echo canceller.
- **Character stage.** Live2D uses the full chat body for its composition. Opening the transcript or keyboard crops the visible stage and touch area. In portrait, the transcript takes up less space while typing to keep the avatar’s face visible. On Android, the avatar occasionally glances away while idle, gives a slight nod when it starts listening, shifts its posture while thinking and moves subtly with the volume of its voice. The inline canvas is capped at 1,280 physical pixels on its longest edge and targets 60 fps. Full-screen mode uses the available resolution and can request a higher refresh rate.
- **Music.** Type or say “Play a song by The Weeknd” or “我想要听许巍的歌曲”. The companion searches for the artist and starts playback. Ask for the next song, a replay or “Stop the music”. Both online and on-device models can select actions for other phrasings. Streaming requires a network connection. The app tries the primary GD Studio API and then the secondary site. Imported recordings play locally. Asking the character to sing “Twinkle, Twinkle, Little Star” uses the installed MOSS voice.
- **Camera companionship.** Download FER+ (35 MB) in Android settings, then choose “Observe only” or “Observe and listen.” With listening enabled, capture continues while SenseVoice transcribes the previous segment. The on-device model uses the selected persona, recent dialogue and front-camera readings to decide when to speak or stay quiet. Both modes accept typed lookups. Observation dialogue and lookup results are cleared when the session ends.
- **Agent actions.** Text, calls and observation support web search, launchable Android app lookup and photo lookup by date. A turn can combine up to three explicit lookups. Web results include source links, app inventories show the matching names and versions, and photo lookups require Android permission. “Export this conversation” writes saved messages and timestamps as UTF-8 text after you approve in the app and choose a destination in the system picker.
- **Personal settings.** Online and offline chat receive the device's local time, UTC offset, app language and selected model. The gender setting defaults to male and can be changed to female.
- **Scheduled messages.** Enable contact in the character’s chat options and allow Android notifications. Choose morning or evening greetings, quiet hours and optional call invitations. The settings show the next planned contact. Greetings are scheduled for 08:30 and 21:30 local time. Saying “I'm heading to a meeting” schedules a follow-up about two hours later. Saying the meeting is over cancels it. “Leave me alone” pauses that character’s contacts for up to four hours. Sending another message can end the pause early. The character can use the current persona and recent dialogue to draft a short message or use a local line offline. Tapping the notification opens the original conversation. Android can wake the app after you leave it or swipe it away. If Android delays ordinary alarms, choose “Allow more timely delivery” in contact settings to open the system’s Alarms & reminders permission. Force Stop in Android settings suspends delivery until the next launch.
- **Desktop GGUF.** Install a `llama-server` build for your hardware and run `python tools/serve_gguf.py path/to/model.gguf`. Connect to the local service in model settings and save. The default port is 8080. Pass `--device cpu` or a device reported by `llama-server --list-devices`. On Windows, Talk2U generated and saved replies using an RTX A4000 Laptop GPU (CUDA), Intel UHD Graphics (Vulkan) and an Intel i7-11850H CPU. MediaTek, Kirin, AMD, Intel NPU and Apple Silicon still need device validation.
- **Character memory.** Online and offline replies can recall earlier conversations with the same character. Retrieval considers up to 24 user messages from each of the four most recent chats assigned to that character and selects up to three relevant excerpts. On the PLK110, Mao and DeepSeek were each given a different hiking password. In a new Mao chat, Huihui Q8_0 answered with Mao’s password on the NPU.

### PLK110 measurements

On December 2, 2026, an earlier arm64 profile test app ran a paired MOSS benchmark on a OnePlus 15 (SM8850). Each build synthesized the same three texts twice using fixed seeds, yielding 2.64–5.20 seconds of audio per sample.

| Measurement | Baseline | Optimized |
| --- | ---: | ---: |
| Time until WAV ready, median (range) | 5.62 s (3.89–6.02) | 4.01 s (2.84–4.39) |
| Time until WAV ready / audio duration | 1.15–1.59× | 0.83–1.20× |
| Peak RSS of the MOSS benchmark process | 871 MiB | 1,128 MiB |
| Inline canvas A/B, median idle PSS / RSS | 490.7 / 649.8 MiB | 456.8 / 614.6 MiB |
| UI frame time P95, idle / keyboard cycles | 5 / 6 ms | 5 / 6 ms |
| 4B GGUF PSS before and after foreground idle | 1,336.6 MiB | 549.4 MiB |
| 4B GGUF PSS before and after background idle | 1,373.5 MiB | 532.6 MiB |

Frame counts and WAV sizes matched across the six synthesis pairs. The native lip-sync envelope matched RMS recomputed from each WAV. One cancellation returned after 337 ms and left no WAV behind. The 4B model unloads after 90 seconds idle in the foreground or 30 seconds idle in the background. The next turn reloaded the model and generated a reply.

The separate app found WeChat without GGUF, reopened a web source after a restart and handled both photo permission denial and access to one selected photo. A call replay injected PCM into SenseVoice and simulated echo-canceller capability. From the end of the input, it took about 0.80 s to receive the transcript, 4.75 s for the MOSS player to acknowledge playback and 11.15 s to resume listening. Two explicit interruptions restored listening in about 0.34–0.35 s.

The updated layout kept the avatar’s eyes and mouth visible with the transcript and Gboard open. Flutter tests cover the fixed projection and clipped touch area at six window sizes. A tap on the avatar’s head triggered a character reaction on the device. Adreno 840 ran Cubism OpenGL ES → AHardwareBuffer → Vulkan, and Android reported 90 Hz in the full-screen test. In two roughly 30-second idle samples with USB power and a 90 Hz display, the inline cap reduced process CPU time per second by about 24%. UI frame time P95 was 5 ms in both samples. Battery temperature was about 41.8°C in both, and sustained cooling remains unmeasured.

The physical microphone run was measured separately from injected replay. The front camera and native recording ran together and were released when observation ended. Android reported AEC and noise suppression enabled. Synthesized speech played through a speaker started a GGUF turn on the NPU, which produced no completed reply within the test window. In a separate GPU build, a typed question in observe-only mode completed generation in 4.46 s after inference began. MOSS reached prefill initialization. A full acoustic round trip, natural interruptions, echo cancellation effectiveness and speaker onset still need acceptance testing.

Lip sync follows the player position through the WAV amplitude envelope and closes the mouth when playback stalls. A pending position read from an interrupted clip can no longer hold up the next clip. FER+ skips expression classification during foreground inference while the camera continues to report face position and brightness. Observation routes direct questions to the model and limits waits for replies and cancellation. Automated checks cover self-talk, explicit requests for quiet and stale replies arriving after cancellation.

On December 3, the separate test app ran the same request for company with Mira and Axel on the OnePlus 15. Two text-only NPU turns reached the first token in 0.48 and 0.50 s and completed in 3.62 and 4.28 s. Mira replied more briefly. Rowan still borrowed a joke from the example. After Axel was renamed to Rowan in the original chat, prior messages remained visible and the new name appeared in text, in a reply to a typed call question and after regeneration. Turning the microphone off and back on kept the camera active. Ending observation released both.

During one physical microphone replay, an NPU turn reached the first token without completing. Another short inference turn completed, with no reply caption on screen or MOSS synthesis in the log. The revised persona prompts, fully acoustic conversation, speaker-to-animation timing and sustained temperature still need hands-on testing.

Scheduled contact was checked with a fixture conversation in a separate build with no launcher entry. The probe passed deferral to 08:00 local time, a request for space, a character rename and recovery of a missing schedule. ColorOS moved one inexact alarm to roughly three days after its requested time. Neither cold-process run produced a notification in the observation window, with exact alarms allowed in both runs and a battery optimization exemption added in the second. Manually triggering the recovery job through ADB posted the Rowan QA notification. Tapping it opened the fixture conversation, which contained one message with the event ID.

The updated test app displayed the installed-app inventory, handled cancellation at the in-app export prompt and opened the system save picker after approval. An earlier version passed picker cancellation and save tests, with the original message text and timestamps in the UTF-8 export. The front camera triggered gaze following and an installed-app lookup completed during observation. Ending the session cleared the temporary result. Hashes of all 22 conversation files matched before and after the session.

On the OnePlus 15 (SM8850), the Android test app downloaded and verified the 35,040,571-byte FER+ model and completed a forward pass on QNN HTP with CPU fallback disabled. Two different grayscale inputs also produced different eight-class outputs in a standalone device probe. During a camera session the test process used 884 MiB RSS. After closing the camera, the native avatar renderer sampled 240 intervals with a median of 11.06 ms and a 95th percentile of 11.33 ms. Flutter reported a 120 Hz display. A person's expression and the character's reaction still need a paired observation.

With a same-size model file and an incorrect SHA-256 digest, the test app reported a FER+ startup failure. The verified file supports face observation. Android's camera service recorded a front-camera disconnect when the app received critical memory pressure. Forcing the low-memory path in a PLK110 test build produced Camera2 hardware face metadata. The first callback contained zero faces. Following a face on a low-memory device still needs validation.

In one 1.0.2 device test, typing “我想要听许巍的歌曲” started Xu Wei’s 《故乡》 with both a desktop Huihui model reached through an OpenAI-compatible test endpoint and Huihui Q8_0 on the phone. Given the indirect request “有点想念许巍了，帮我挑点他的音乐听听吧”, the two models started 《空谷幽兰》 and 《旅行》 respectively. During calls, the tests typed requests to play, change, replay and stop music. A new playback entry appeared in the original conversation after replay started, and stopping playback restored microphone capture. A separate test supplied prerecorded speech to SenseVoice. Commercial cloud endpoints, a person speaking the Xu Wei request and natural interruptions still need verification. The `.org` backup API returned `Invalid request` and HTTP 403 in separate checks. Playback through that backup remains unverified.

DeepSeek’s eyes were open in 22, 22, 24 and 22 of 24 samples while listening, thinking, speaking and comforting, respectively. The peak head angle during ordinary speech was 3.70°. An 18.82-second MOSS rendition of “Twinkle, Twinkle, Little Star” played on the speaker with zero transcripts or unintended interruptions, and microphone capture resumed afterwards. The separate test app also imported a character JSON file and opened the installed model menu and the message long-press menu.

| Scenario in the separate test app | Measurement |
| --- | ---: |
| Mao dancing, 240 consecutive frame intervals | P50 11.07 ms, P95 11.61 ms |
| System wallpaper preview, 240 intervals each for Mao / DeepSeek | P50 16.59 / 16.57 ms, P95 17.33 / 17.19 ms |
| Uploaded RGBA base textures for Mao | 16 MiB |
| Process RSS during dance / camera observation with FER+ | 631 / 879 MiB |
| MOSS startup in this run / process RSS during playback | 145.60 s / 880 MiB |
| Another page covering chat | 714 MiB RSS, native frame count held at 22,137 |

The 1.0.2 arm64 release was signed with the original certificate and installed over the existing app on the PLK110. The installed APK and the release file both have SHA-256 `19cd41303943664d5c8eb4ff1e9ccd4b26b947f79408a27417490420a927ee0c`. Package name, UID, data directory and first-install time matched. Read-only hashes of 23 files matched across the final installation, including the current conversation and index, character data, settings and installed Huihui GGUF. The decoded conversation contained one message whose fingerprint matched the visible text. The index matched the stored title, preview and update time. That conversation was created at 00:40, after the 00:30 snapshot of 1.0.1 and before the first installation of 1.0.2. The earlier snapshot counted an empty-chat hint as a message, and one old title could not be matched. Retention of all historical conversations across the first upgrade remains unverified.

On the final 1.0.2 release chat screen, one `dumpsys meminfo` sample gave 523.7 MiB PSS and 675.9 MiB RSS. Three samples on the same phone with 1.0.1 gave 514.8–521.1 MiB PSS and 670.8–679.7 MiB RSS. PSS apportions shared pages across processes. RSS counts all resident pages mapped by the process.

Both avatars passed mesh hit tests for seven regions including hands, legs and feet. Both rendered in the system wallpaper preview. DeepSeek's wallpaper sample included one interval of approximately 70 seconds. In a separate run, Android froze the wallpaper process while reporting the preview as visible. The avatar moved before the screen went to sleep. The test could not verify movement within 150 seconds of waking the screen. The tests captured frames from the physical microphone. Live spoken song requests, natural human interruptions, perceived audio quality and sustained power consumption still need hands-on testing.

The separate test app scheduled the two-hour meeting follow-up and received a notification with a shortened wait. Tapping an existing notification cold-started the app and displayed the follow-up in its original chat. With the test process set to 23:00–23:59 local time, quiet hours preserved the reminder UUID, moved it to 08:00 the next morning and suppressed the overnight notification. Actual 08:00 delivery is unverified.

Cold-process delivery still fails on the PLK110. A reminder due in 30 seconds was still pending 15 minutes after the separate test process exited. In a repeat run, Android marked the recovery job `READY` and then reported `Error executing JobStatus`. After an Android Task Manager stop, a separate 175-second observation also recorded no system-initiated process start. In an earlier test, reopening the app posted the notification and saved one follow-up in the original chat. Its event UUID appeared exactly once on disk.

The separate 1.0.1 test app also exercised an interruption after the chat message was saved and before its notification was posted. Retrying the same event on the PLK110 produced one notification with the saved text. The original conversation file contained exactly one copy of the event UUID.

On Windows, the settings page discovered a running model via `/v1/models` and saved it as the selected provider. With SmolLM2-135M-Instruct Q4_K_M, a 4096-token context and a single slot, llama.cpp offloaded 31/31 layers to the RTX A4000 Laptop GPU. Its model, KV and compute buffers used 98.93, 90.00 and 17.51 MiB respectively. One 26-token decode took 55.07 ms. A 4B model requires its own measurements.

The same small model offloaded all 31 layers to Intel UHD Graphics. Vulkan reported 98.87 MiB for the model buffer, 90.00 MiB for KV and 17.51 MiB for compute. One 48-token decode took 657.88 ms. This integrated GPU uses shared system memory.

## Model downloads

Speech and local inference weights are installed separately. [Download model files](https://1drv.ms/f/c/716401d0cdd5bd0e/IgDdaEU7EX-mRqR-h47_q-UUAftK4GNb5I9nDv1JGAVG0ik?e=VTbi0P)

## Capability Matrix

| Capability | Status | Implementation |
| --- | --- | --- |
| Zhipu GLM | Implemented | OpenAI-compatible wire over the shared `courierust` transport, same SSE parser as every other provider |
| DeepSeek, OpenAI, Kimi, Qwen | Implemented | OpenAI-compatible streaming adapters |
| Anthropic | Implemented | Messages API headers, request conversion, and Anthropic SSE |
| Local memory and knowledge | Implemented | Rust local storage, recent context, summaries, and fact retrieval; durable system blocks are kept within a token budget |
| Android local LLM | Implemented | Upstream Qwen3 and its Huihui derivative use QAIRT or Q4_0/Q8_0 GGUF. GGUF tries HTP, OpenCL and CPU in order. The 4096-token context reserves 512–3072 tokens for output according to the prompt length |
| Offline STT | Implemented | sherpa-onnx SenseVoice 2024-07-17 INT8 QNN context on SM8850, preserving ASR/LID/SER/AED results |
| Continuous voice call | Android | Capture pauses during playback by default. Opt-in voice interruption uses hardware AEC, reference-anchored double-talk detection and transcript filtering |
| Regenerate | Implemented | The rejected reply is excluded from the new prompt, an explicit anti-repetition directive is added, sampling uses temperature/top_p 0.95, and the old message is replaced in place |
| Idle resource use | Implemented | Startup only probes MOSS/QNN capability and loads HTP contexts on the first utterance; no 1 Hz telemetry polling, no always-on 30 ms stream timer, no automatic synthesis outside call mode, and Live2D stops continuous rendering in the background, off-screen, or under reduced motion |
| Android offline TTS | Conditional | MOSS prefill/decode on QNN HTP and sampler/codec on ORT CPU; no system TTS fallback; emoji, Markdown, code, URLs and blank lines are filtered before synthesis |
| Windows/Linux offline TTS | Not implemented | The current desktop speech path only provides SenseVoice STT |
| Live2D | Conditional | Cubism SDK for Native 5 R.5 with C++/OpenGL ES on Android; WebView2 on Windows and CEF on Linux |
| Live2D semantic cues | Implemented, model-dependent | Context, emoji and silent stage directions select configured motion or expression mappings; equivalent performances rotate within a long reply |
| Android Live2D GPU rendering | Implemented | Native C++ Cubism OpenGL ES renderer; software GL implementations are rejected and ready follows the first valid frame |
| Android front-camera gaze following | Explicit opt-in | After model verification, ML Kit locates the face and FER+ estimates smile and sadness locally. Low-memory devices follow Camera2 face bounds. Hiding the chat, critical memory pressure or switching observation off closes the camera |
| Liveness / identity verification | Not implemented and not claimed | RGB face detection cannot tell a person from a photo, screen or mask; `livenessVerified` is always `false` and the UI only says a face was detected |
| Android NNAPI diagnostics | Implemented | Device name, version, type, and feature level; CPU devices are excluded from accelerator results |

An implemented online provider still requires a valid API key, account quota, reachable endpoint, and a model ID enabled for that account.

## Research Contributions

The AHCA paper in `docs/emotion_aware_rag_paper.tex` covers the context layer (identity anchoring, tiered memory, W-RRF retrieval, emotional decay, diversity regulation). On top of it this repository implements four systems-level mechanisms that are code paths, not diagrams:

1. **Reference-anchored turn taking (RATT).** When voice interruption is enabled and Android attaches an active echo canceller, the detector compares microphone energy against the synthesized reply using a 20 ms amplitude envelope and a 180 ms peak hold. The default speakerphone setting pauses capture during playback. [Detector and evaluation protocol](docs/reference_anchored_turn_taking.tex)
2. **Regeneration without self-priming.** The rejected reply is excluded from the new prompt, its opening/ending/shape become an explicit anti-repetition constraint, temperature and top-p are raised together, and the message id is preserved on success. The point is that regeneration is not resampling: it is a forced divergence from a specific prior output. See `chat_engine.rs::regenerate_response_with_snapshot`.
3. **Non-verbal affect transduction.** MOSS exposes neither an emotion parameter nor SSML. Emoji and Markdown structure are mapped to pauses and punctuation the vocoder handles correctly, and the same symbols decide the sustained expression for the whole reply; an emoji-only reply skips synthesis. See `speech_text_normalizer.dart`.
4. **Playback-anchored performance timeline.** The generated WAV envelope is the time base; silent stage directions, emotion words and emoji offsets drive frame-level Live2D cues, with equivalent performances rotating inside an emotion family. See `offline_speech_service.dart` and `live2d_native_renderer.cpp`.

No number is claimed without a corpus: barge-in latency, false-interruption rate, self-echo turn rate and over-suppression rate are specified as a protocol with ablations in the paper section, and the repository deliberately does not hard-code results.

## Rust dependency boundaries

The Rust core keeps one crate per job. Every dependency owns exactly one concern, and no two of them implement the same concern:

| crate | Role | Where |
| --- | --- | --- |
| `courierust` | The only outbound HTTP/TLS implementation: incremental SSE parsing, retry without replay, Android trust-anchor loading | `rust/src/api/transport.rs` |
| `rustglm` | The Zhipu contract only: model capability registry, `thinking` and streamed-chunk wire types. Its HTTP client is deliberately unused — see the Zhipu section | `rust/src/api/model_policy.rs` |
| `rustbinary` | Conversation envelope on disk (`T2UB` magic + version + bounded decode), read-only migration of the old format; v2 adds zlib compression | `rust/src/api/storage_codec.rs` |
| `tzcraft` | The single time source: 128-bit nanosecond `Ticks`, floor semantics, identical on every platform | `rust/src/api/clock.rs` |
| `recurse-x` | Independent recursive DNS, cross-checked against the device resolver to separate hijack from path failure | `rust/src/api/network_diagnosis.rs` |
| `nextjson` | Serialisation derives for persisted structs | `rust/src/api/data_models.rs` |

`reqwest` and `rustls` do not appear anywhere in the dependency tree. Every provider — Zhipu, DeepSeek, OpenAI, Kimi, Qwen, custom endpoints — goes out through the same `courierust` client, which on Android reads trust anchors from `/apex/com.android.conscrypt/cacerts` and `/system/etc/security/cacerts` because the crate's own `load_system()` only knows the Linux bundle layout. That loader is why the app trusts exactly what the device trusts, including user-installed CAs.

See [docs/rust_stack.md](docs/rust_stack.md) for the design rationale, migration semantics, and verification commands.

## Architecture

```text
Flutter UI
  |-- chat, characters, memory, and provider selection
  |-- Android GLSurfaceView / Native C++ Cubism OpenGL ES
  |-- Windows WebView2 / Linux CEF Live2D host
  |-- Android GenieX SDK -> QAIRT QNN HTP/NPU, or llama.cpp -> ggml-hexagon NPU -> Qwen3-4B (abliterated or upstream)
  |-- sherpa-onnx Kotlin/JNI SenseVoice QNN STT (SM8850 HTP)
  |-- Native MOSS JNI: QNN HTP prefill/decode + ORT CPU sampler/codec
  `-- Flutter platform channel for MOSS package import and synthesis
                 |
          flutter_rust_bridge
                 |
Rust core
  |-- provider adapters and streaming
  |-- conversation engine
  |-- memory and knowledge storage
  `-- Discord bridge
```

Provider selection only determines where the next request is sent. Conversation history, character prompts, summaries, and retrieved facts remain associated with the conversation, so a conversation can continue after changing providers.

### Local storage and long context

- `T2UB` v2 serialises with `rustbinary`, then wraps the payload in zlib only when that is actually smaller. The header stores the uncompressed length; decoding enforces both that length and a 64 MiB ceiling, so a compressed payload cannot expand into an unbounded allocation. v1 files remain readable and are rewritten in v2 on the first write.
- A `.t2ui` sidecar caches the title, last-message preview, model and timestamp. Listing conversations reads that tiny file instead of decompressing every message; a missing or corrupt cache falls back to a full decode and is rebuilt.
- `MemoryEngine` summaries, fact tiers and retrieval stay independent of the conversation file. Trimming the prompt window never deletes history, and the next turn still continues the same conversation.
- The on-device transformer KV cache belongs to GenieX. The app does not read, reuse or rewind it; what is optimised here is prompt budgeting, context selection and persistence cost. The native session still owns the KV lifecycle each turn.

### Long replies are continued, not silently cut

- The on-device model no longer reserves a fixed 1024 tokens. Each turn computes `4096 - actual prompt - 128`, so a short prompt can use up to 3072 output tokens and a long history still keeps 512. An oversized system prompt is trimmed from the tail, never at the expense of the newest user question.
- For cloud streams, `finish_reason: "length"` (OpenAI-compatible) or `stop_reason: "max_tokens"` (Anthropic) triggers at most two continuation turns in Rust. The last 3000 characters of the reply become an assistant prefix, a system directive asks to continue without repetition, and a synthetic user "continue" exists only in that request. New deltas append to the same reply and only one final `Done` is emitted.
- A failed continuation keeps the long reply that was already received. The loop stops at 64K characters or two non-growing rounds, so it cannot spin forever. The provider's `max_tokens` remains a real ceiling; this is bounded continuation, not an infinite-length claim.

## Design system: Material 3 Expressive

The UI only uses Material 3 / Material 3 Expressive components. The contract lives in [docs/design_system.md](docs/design_system.md); the implementation is concentrated in three places:

- `lib/src/theme/app_shapes.dart`: the M3 shape scale (4 / 8 / 12 / 16 / 28 / stadium) and semantic roles (`surface`, `overlay`, `field`, `sheet`, `drawer`, `fab`, `pill`, `badge`, chat bubble), all built from `RoundedSuperellipseBorder`. No page writes a corner radius inline.
- `lib/src/theme/app_motion.dart`: references the `Durations` and `Easing` tokens Flutter exports; the shared-axis page transition runs 400 ms forward and 300 ms back; `FluidSwitcher` owns in-page swaps; reduced motion renders the final state directly.
- `lib/src/rendering/aurora_engine.dart` + `lib/src/widgets/aurora_backdrop.dart`: one `Ticker` for the whole app, broadcasting at 30 Hz. The aurora is rasterised once into a `ui.Image` (55 % of logical size) after the theme and size settle; each frame is then a single translated blit. A 180 ms debounce prevents per-frame rasterisation during theme animation, and background or reduced-motion states park on a deterministic phase.

Component choices: `Expansible` for the reasoning panel, `ActionChip` for message actions, `MenuAnchor` for model installation, and `BottomSheetThemeData` for the drag handle. No hand-painted chrome.

The on-device model card lists **both** `Qwen/Qwen3-4B-Instruct-2507` and the abliterated derivative, upstream first: the upstream checkpoint keeps the AI Hub download, and both accept a QAIRT bundle or a GGUF. The install target is explicit instead of being hidden behind a single "the model" row.

Verification: `dart analyze lib test` and `flutter test`. `test/rendering/design_system_test.dart` locks the shape scale, the 30 Hz notification ceiling, reduced-motion parking, and the layer count of `FluidSwitcher` before and after a swap.

## Dependency policy

Dart direct dependencies track the latest stable releases (`dart pub outdated`
reports no outdated direct dependency), with three deliberate pins:

- `flutter_rust_bridge` is exactly `2.13.0`: `lib/src/rust/**` and
  `rust/src/frb_generated.rs` are produced by that generator and the runtime
  validates the pair. Upgrading means regenerating the whole bridge, not editing
  one line in `pubspec.yaml`.
- `intl` stays `any`; `flutter_localizations` owns the version, and a hand-written
  constraint only fights the Flutter SDK.
- Upstream `flutter_markdown` is discontinued; the maintained
  `flutter_markdown_plus 1.0.12` fork is used with the same
  `MarkdownBody`/`MarkdownStyleSheet` API.

Rust direct dependencies also track the latest stable releases; `cargo update`
handles transitive crates. `jni = 0.22.4` is an exact ABI pin, and `libc` exists
only for the passive Android GGML probe. There are no `dependency_overrides`:
transitive versions are what pub/cargo resolve under the Flutter SDK and plugin
constraints, not versions forced by hand.

## Build Requirements

- Flutter matching the SDK constraint in `pubspec.yaml`
- Rust stable and the MSVC toolchain on Windows
- JDK 17
- Android SDK 36, Build Tools 36, NDK `28.0.12674087`, and CMake `3.22.1`
- Cubism SDK for Native 5 R.5 obtained under the applicable Live2D terms; the default path is `D:\CubismSdkForNative-5`
- Visual Studio C++ desktop tools for Windows builds
- Flutter Linux desktop dependencies, GTK 3, CMake, Ninja, and a C++ toolchain for Linux builds

```powershell
$env:TALK2U_CUBISM_SDK_ROOT='D:\CubismSdkForNative-5'
flutter pub get

Push-Location rust
cargo test --all-targets
Pop-Location

flutter test
flutter analyze lib test
flutter build apk --debug --target-platform android-arm64
```

The Android package is currently restricted to `arm64-v8a`. Every enabled ABI must contain compatible Flutter, Rust, plugin, ONNX Runtime, and optional vendor runtime libraries.

### 16 KB page size

Play requires 16 KB page support for new apps and updates targeting Android 15+ from 2025-11-01. Two independent constraints must both hold: every `PT_LOAD` segment needs `p_align >= 16384` (power of two, congruent `p_vaddr - p_offset`), and any **stored** `lib/*.so` needs a 16 KB-aligned ZIP data offset (`zipalign -P 16`); if libraries are compressed instead, the constraint applies to the ELF extracted at install time.

This repository applies `-Wl,-z,max-page-size=16384 -Wl,-z,common-page-size=16384` through CMake `add_link_options` for every shared target, and through both `rust/.cargo/config.toml` and Cargokit's `android_environment.dart` for the Rust cdylib. The Cargokit copy is required: `CARGO_ENCODED_RUSTFLAGS` overrides Cargo config target flags, so config.toml alone leaves `librust_lib_talk2u.so` 4 KB aligned in a Flutter build.

Prebuilt dependencies cannot be fixed by flags. `tools/verify_android_native.py` parses real ELF program headers, ZIP local headers and compression methods, and classifies Hexagon DSP firmware (`e_machine=164`) separately. Gradle runs the same checker after native-lib merge, `assemble*` and `bundle*`, failing the build instead of shipping an incompatible library.

Measured in this workspace: 49 packaged Android host ELFs satisfy 16 KB and 14 Hexagon DSP files are listed separately. The previously installed `base.apk` stored 45 libraries at non-16 KB ZIP offsets; because that APK also used `extractNativeLibs=true`, this alone does not prove failure on 16 KB devices, but it does not satisfy the direct-mmap path. `so` was removed from `noCompress` so the build now uses the officially supported compressed-and-extracted layout. A freshly built `librust_lib_talk2u.so` passes the auditor. None of this substitutes for installing on a device whose `getconf PAGE_SIZE` is 16384; the currently attached device reports 4096.

Gradle and CMake consume the Framework sources, OpenGL ES shaders, headers, and ARM64 Core static library directly from the external SDK. Do not commit `Live2DCubismCore`, copied Core headers, or the Cubism SDK to a public repository. The local APK statically links Core into `libtalk2u_live2d.so`; binary distribution remains subject to the Live2D license accepted by the builder.

## Zhipu

Zhipu is not a second transport. Its endpoint speaks the OpenAI chat-completions wire, so it goes through the same `transport::post_stream` + SSE state machine as every other provider; only `api_url`, `api_key` and the model id differ. There is one TLS trust store, one retry policy and one parser to reason about.

`rustglm` 1.1.0 is still a dependency, but not as the HTTP client — its client resolves trust anchors with `TlsSettings::with_system_roots()`, which only knows the Linux bundle layout and therefore cannot verify anything on Android. What it is used for is the part only it knows:

* `ModelCapabilities::of(model)` decides whether a model reasons, and whether `thinking.type: "disabled"` is legal for it. `glm-4.7` and `glm-4.7-flash` always reason and answer `400` to that flag, so the app omits the field instead of asserting it — the previous hand-written table got this wrong and also invented a `budget_tokens` key the vendor type does not have.
* `Thinking` produces the exact `thinking` object, serialised by the crate.
* `ChatCompletionChunk` decodes streamed deltas, including content delivered as parts rather than a string.

Business codes are classified from the body, since GLM reports quota and concurrency problems in `error.code` rather than in the status line:

| Response | Talk2U error | Retryable |
| --- | --- | --- |
| `error.code` 1302 / 1303 / 1305 (concurrency, rate, overload) | Rate limit | Yes, with backoff |
| `error.code` 1001–1004, 1110–1112, 1120–1121 | Authentication | No |
| `error.code` 1113, 1304, 1308, 1310 (balance, daily/monthly quota) | GLM business error | No |
| HTTP 401/403 without a code | Authentication | No |
| HTTP 429 without a code | Rate limit | Yes |
| HTTP 5xx without a code | API error | Yes |
| Non-JSON body | API error with the body truncated to 1000 chars | By status |

A stream that ends with a JSON `error` object, or with `finish_reason: "sensitive"`, surfaces as a stream error instead of a silent empty reply.

## Android Hardware TTS

MOSS-TTS-Nano uses prefill and recurrent decode on QNN HTP, with the local sampler and audio codec on ORT CPU. With sufficient memory, the CPU codec runs in parallel with token generation through a bounded queue. Low-memory devices and memory pressure use sequential sessions. The PCM16 writer computes 20 ms RMS frames for lip sync. Dart can read the WAV when the envelope is absent.

The HTP stages disable CPU EP fallback. The runtime reports the explicit mixed plan `QNN_HTP(prefill,decode)+ORT_CPU(sampler,codec)` only after a real synthesis returns a structurally valid WAV. Generic NNAPI is not used as Qualcomm execution evidence.

### Streaming speech: sentence-level pipeline

Call mode and normal chat no longer wait for the whole reply to be saved. `ChatState.responseEvents` broadcasts the exact model deltas; call mode hands them to `CallSession`, normal chat to `NormalReplySpeech`. `SpeechStreamSegmenter` splits them and `MossTtsService.speakStream` synthesises and plays concurrently:

- The first complete sentence (`。 ！ ？ ! ? …`; an English `.` only when followed by whitespace/end and not part of a decimal, URL or e-mail) starts synthesis immediately. Later sentences are prefetched while the first one plays.
- If playback catches up before the next sentence is complete, the splitter releases the clause up to the last ASCII comma, ideographic comma or semicolon. That fallback keeps the voice moving without inventing words; the remainder is emitted when the sentence finishes.
- Punctuation inside brackets is not a boundary. Fenced Markdown code is discarded as a block, including when the triple-backtick marker is split across two deltas.
- Emoji, zero-width characters, bidi controls, full-width spaces and soft hyphens are stripped or folded before MOSS sees them; an emoji-only fragment never triggers empty synthesis.
- Every cut is a rune index, so non-BMP characters (emoji, CJK Extension B) cannot be split by a UTF-16 surrogate offset.
- Normal chat enables **Auto-read replies** by default; the chat options sheet can turn it off. With auto-read off, the speaker button still starts from the partial text while generation is running and continues with later sentences. Reading a completed reply keeps the one-shot path.
- Call mode ignores the auto-read switch because it has its own microphone turn lifecycle, but both modes share the same segmenter, synthesis queue and cancellation semantics.

The implementation is `lib/src/services/speech_stream.dart`, `normal_speech.dart`, `MossTtsService.speakStream`, and the streaming state in `call_session.dart`. `speech_stream_test.dart`, `normal_speech_test.dart` and `call_session_test.dart` lock sentence release, comma fallback, fence removal, non-BMP boundaries, auto/manual start, and "first sentence starts TTS before completion".

### Memory pressure trimming

`onTrimMemory` now reclaims the Dart-side allocations instead of only cancelling one utterance:

- `MainActivity.onTrimMemory` sends `trim` over the `talk2u/memory` channel from `RUNNING_LOW` up; at `RUNNING_CRITICAL` it also calls `closeMossEngine()` to drop the QNN/ORT sessions. The next utterance rebuilds them from the on-disk context cache.
- `lib/src/services/memory_pressure_service.dart` clears the Flutter `ImageCache` (including live images) and deletes synthesised WAVs that nothing is playing. `MossTtsService.trimAudioCache()` skips while speech is playing, so the active file is never removed.
- Startup bounds the image cache to 64 entries / 32 MiB instead of Flutter's 1000 / 100 MB default. This UI loads no remote images, so the default only lets decoded bitmaps accumulate in long sessions.
- `test/services/memory_pressure_service_test.dart` locks both the bound and the "clear images once, release audio once" behaviour.

An earlier build on the PLK110 used about 425 MB TOTAL PSS while idle after a cold start (Native Heap 110 MB, Unknown 135 MB, Other mmap 79 MB and `.so` 56 MB). Sending `adb shell am send-trim-memory com.blue.talk2u RUNNING_LOW` changed PSS by less than 1 MB in that run. The PLK110 measurements above include chat-screen samples for the delivered release.

Android uses the same matching ONNX Runtime `1.26.0/API 26` core and QNN Plugin EP `2.4.0` artifacts as the reference project. Gradle enforces fixed SHA-256 values for the ORT core, Plugin EP, and C API header, preventing ABI mixing. QAIRT host libraries and the HTP skel come from a legally installed SDK. Prefill/decode use QNN HTP; sampler/codec use multithreaded ORT CPU and are never reported as NPU work. Physical-device graph execution remains mandatory proof.

### Qualcomm QNN HTP

QAIRT 2.48 is used to prepare fixed-shape recurrent graphs. V81 rejects the sampler's `QNN_CumulativeSum`, so that stage remains on ORT CPU. Raw dynamic ONNX is never accepted by the Android importer.

Supply local artifacts through Gradle properties or environment variables:

```powershell
$env:TALK2U_QNN_SDK_ROOT='D:\Qualcomm AI Engine Direct SDK'
$env:TALK2U_QNN_HTP_ARCH='v81'
flutter build apk --debug --target-platform android-arm64
```

MOSS deployment requires:

1. Prefill and decode finalize for SM8850/V81.
2. A fixed-capacity decode graph consumes its own outputs for 375 steps.
3. A physical SM8850 generates and plays a valid WAV.
4. Every deployment file is covered by the manifest size and SHA-256 checks.

Library presence or provider enumeration is never treated as execution proof.

The repository ships the manifest and tokenizer metadata only: 9 of the 13 declared files (about 684 MiB of `*.data` / `*.qnn.onnx`) have to be obtained separately. Before importing, audit the package with exactly the rules the app enforces, so a missing file is named instead of surfacing as a generic import failure on the phone:

```powershell
python tools/check_moss_package.py model/TTS/moss-qnn-v81-streaming
python tools/check_moss_package.py C:\Downloads\moss-qnn-v81-streaming.zip
```

Exit codes: `0` complete and verified, `2` missing file / wrong size / SHA-256 mismatch, `1` usage or manifest error. `--json` prints the machine-readable report and `--no-hashes` does a size-only pre-check. The Android importer reports the same list through the `moss_package_incomplete` error code, which the UI renders as "The deployment package is incomplete or damaged. Check: …".

When the runtime files are correct but the manifest that travelled with them is stale, only the manifest needs replacing:

```powershell
python tools/check_moss_package.py C:\Downloads\moss-qnn-v81-streaming.zip `
  --rewrite-manifest model/TTS/moss-qnn-v81-streaming/moss-qnn-deployment.json `
  --output build/moss-qnn-v81-streaming.zip
```

The rewrite is written only if every file already matches the replacement manifest; otherwise the output is deleted and the command fails, so a corrupt package can never be laundered into an accepted one. The package found in `C:\Users\blueo\OneDrive\GitHub Resources\Talk2U` is exactly this case: all 13 files (684.4 MiB) match, only the embedded `browser_poc_manifest.json` entry was stale. The repaired archive is `build/moss-qnn-v81-streaming.zip`, verified by the same rules.

### OnePlus 15 import and NPU execution (measured)

On 2026-11-16 a full run was completed on `PLK110` (SM8850, Android API 37, 4096-byte pages):

1. The repaired 317 MiB ZIP was imported through Settings; Kotlin extracted it and validated all 13 files (684.4 MiB) before atomically replacing the install directory.
2. `MossTtsQnn` registered the QNN Plugin EP (1 device), loaded `libQnnHtpV81Skel.so` on the CDSP domain, and generated plus reused prefill/decode QNN context binaries (`prefill_v2_q248_*.ctx.onnx`, `decode_v2_*.ctx.onnx`).
3. Two real syntheses returned `provider=QNN_HTP(prefill,decode)+ORT_CPU(sampler,codec)`: 3475 ms / 20 frames and 4348 ms / 49 frames. The UI reports `TTS · Qualcomm QNN HTP + ORT CPU`.

Not verified on this hardware: 16 KB page size (the device reports 4096), subjective audio quality, and long-call thermal/battery behaviour. Do not claim those as passed.

### Huawei and NNAPI

The repository does not contain or directly integrate licensed Huawei HiAI DDK binaries. Generic NNAPI is not used as a substitute for Qualcomm QNN, so MOSS is unavailable on the Huawei Mate 10 Pro in the current implementation. NNAPI enumeration remains diagnostic only and is never used as evidence of MOSS hardware execution.

The OnePlus 15 (PLK110, SM8850) has run MOSS synthesis and SenseVoice recognition on the installed speech deployments. Huawei Mate 10 Pro hardware has yet to be tested.

### Separate Local LLM Path

MOSS and Qwen use separate sessions. In settings, choose `Qwen/Qwen3-4B-Instruct-2507` for the upstream AI Hub bundle or select `huihui-ai/Huihui-Qwen3-4B-Instruct-2507-abliterated` to import that derivative. QAIRT bundles use QNN HTP with a 4096-token context. The Android GGUF importer accepts Q4_0 and Q8_0. Import first validates the staged file and then replaces the installed model. The Huihui Q8_0 GGUF is 4,280,405,792 bytes. The runtime records backend failures and labels the session used for generation. [Model formats, quantization and diagnostics](docs/on_device_llm.md)

The prompt does not depend on the SDK's Jinja renderer: GenieX 0.3.17 returns an empty `applyChatTemplate` result for Qwen3 bundles. ChatML is now rendered in Rust (`rust/src/api/chatml.rs`) and reached through JNI: `<|im_start|>role\ncontent<|im_end|>\n`, finished with `<|im_start|>assistant\n`, every `<|...|>` span stripped from message content, and a 1 MiB prompt budget. A reply that leaks control tokens is rejected instead of rendered. Streaming text is coalesced to one platform-channel frame every 50 ms, so a multi-thousand-token reply costs tens of frames instead of one whole-string copy per token.

## Continuous Speech

The call button enables an Android turn loop:

```text
listen -> final recognition -> send -> generate -> speak -> resume listening
```

Android recognition always uses the installed SenseVoice INT8 model through sherpa-onnx. The turn loop lives in `CallSession` (idle / listening / thinking / speaking / halted) instead of a set of page booleans.

`FullDuplexAudioCapture` opens `AudioRecord` with `VOICE_COMMUNICATION`, attaches Android's `AcousticEchoCanceler` to the active audio session and reads back its `enabled` state. This reports effect activation. Acoustic performance requires a physical test.

| Platform measurement | Mode | Microphone during playback |
| --- | --- | --- |
| Default settings | protected speakerphone | capture resumes after playback ends or is stopped |
| Voice interruption enabled and AEC attached with `enabled == true` | full duplex | spoken replies accept voice interruption, music pauses capture |
| AEC unavailable or refused | half duplex | closed until playback ends |

The status row states which mode is active, so a device limitation cannot be mistaken for a broken barge-in.

Full duplex does not use a bare energy threshold. It uses the agent's own playback as the reference (`ReferenceAnchoredEchoGate`): the 20 ms amplitude envelope of the synthesised audio is the known reference, a 180 ms peak-hold removes the device-dependent 20–120 ms delay, and the residual is predicted as `E = λR`. A frame counts as near-end speech only after 140 ms of observed energy above `max(noiseFloor × 3.2, 1.6E + 0.012)`; `λ = 0.18` with a verified canceller and `0.55` without. The derivation and full protocol are in [docs/reference_anchored_turn_taking.tex](docs/reference_anchored_turn_taking.tex).

Energy says *when* to yield, not *whether* the transcript is the user's. A second gate (`SelfEchoTranscriptFilter`) compares the transcript against the text actually spoken in the last 8 seconds using a character-bigram Dice coefficient: `≥ 0.6`, or an 8+ character substring, is dropped. Transcripts shorter than six normalised characters are never rejected, so a real "好的" survives.

Interruption paths:

1. With voice interruption enabled, sustained user speech can interrupt a spoken reply and start the next turn.
2. Use the stop control or send “Stop the music” to end playback.
3. Type in the composer: playback stops and the turn is marked as awaiting a reply.

Two guards exist because this is now real full duplex: energy-based interruption is ignored for 900 ms after a turn is dispatched (otherwise the tail of the utterance that started the turn cancels the reply it triggered), and in the `thinking` state the reference is zero, so sustained speech is treated as a genuine interrupt and cancels generation. A 120 s idle turn timer returns the floor.

The call requires both offline STT and offline TTS on the same device. The Windows/Linux desktop build cannot start a complete offline call until desktop TTS is implemented.

Observation keeps the microphone open across SenseVoice segments and queues up to two pending segments. Repeated capture failures return the session to camera-only mode. An explicit request for quiet produces silence. Without active echo cancellation, proactive replies appear as captions and a direct spoken reply pauses capture immediately before playback. Leaving the chat or backgrounding the app closes both sensors.

SenseVoice warms up after sustained voice activity and can unload after 30 seconds with neither capture nor recognition active. MOSS uses QNN HTP for prefill and decode and ORT CPU for sampler and codec. Parallel codec work requires sufficient memory, battery saver to be off and a thermal status below moderate. The camera lowers its analysis rate when battery saver or thermal status calls for it. Sustained thermals, power draw and peak memory with camera and speech active together still need device measurements.

## Speech Text Normalization

Replies are normalized before synthesis instead of sending Markdown and emoji to the vocoder:

- Reasoning blocks (`<think>`, `<analysis>`), fenced code, inline code, URLs, emails, HTML and emoji shortcodes are removed.
- Markdown headings, list markers, blockquotes, table rules and emphasis markers are removed; link labels are kept.
- Emoji are never spoken. They become natural pauses or affect the sustained emotion, and an emoji-only reply is skipped entirely.
- Blank lines collapse into sentence pauses; newline characters never reach MOSS. Ellipses and repeated punctuation normalize to a single natural pause.
- Stage directions stay silent but keep their timeline offsets; explanatory parentheses such as `NNAPI (Neural Networks API)` remain spoken.

MOSS-TTS-Nano's public JNI accepts only text and a voice id; it has no separate emotion parameter. Emotional delivery therefore relies on preserving the model's expressive punctuation and mapping emoji to standard pauses (`，`, `……`, `！`, `？`). The dominant emotion also selects the avatar's first expression and is carried through the per-sentence cue timeline; no unsupported SSML or invented emotion weights are used.

## Silent Stage Directions

Speech preparation distinguishes stage directions from explanatory parentheses. For example:

```text
Input:  Girl: (laughs) You said it so well!
Spoken: You said it so well!
Cue:    happy at spoken offset 0
```

Parenthesized or bracketed content is removed only when it contains recognized action or emotion terms. Explanatory text such as `NNAPI (Neural Networks API)` remains spoken. Asterisk actions such as `*wave*` are silent and still produce a semantic cue. Offsets follow the cleaned UTF-16 text passed to the avatar.

### Regeneration semantics

Regeneration is not the same prompt sent twice. The Rust engine excludes the rejected reply from the new context, writes the old opening/ending/paragraph shape into an explicit anti-repetition directive, adds a time-rotated creative direction, and samples at `temperature=0.95` / `top_p=0.95`. On success the previous message is replaced in place and keeps its id; on failure or cancellation the old reply is left untouched.

Actual motion quality depends on the imported model. Talk2U only plays a motion or expression that is explicitly mapped in `talk2u.avatar.json` or can be verified from model metadata. It does not assign semantics to arbitrary numbered motion files. Emotion families rotate through equivalent variants (`happy` → `happySoft` → `excited`) so long replies do not repeat one motion, and the native renderer layers slow gaze drift, head sway and speech-driven body movement on standard Cubism parameters when the model exposes them.

## Live2D and GPU Rendering

This project explicitly uses the Live2D Cubism SDK. Android renders through `AndroidView` -> `GLSurfaceView` -> `libtalk2u_live2d.so` -> Cubism SDK for Native 5 R.5 Framework/Core -> OpenGL ES. Model updates, motions, expressions, physics, pose, breathing, eye blink, lip sync, texture upload, and drawing run in Native C++. The renderer rejects SwiftShader, llvmpipe, softpipe, lavapipe, and software-labelled GL implementations. It reports ready only after the first frame completes without a GL error.

The separate native probe creates a Vulkan logical device and an EGL OpenGL ES context. Those results prove API availability only. The current Live2D frame is identified by `Cubism Native OpenGL ES`, the renderer/vendor/version strings from its own GL context, and an increasing `frameCount`. A Vulkan probe pass must not be reported as Cubism Vulkan rendering.

Windows and Linux retain the existing WebView2/CEF + Pixi path. The repository contains neither Native Cubism Core nor `live2dcubismcore.min.js`, and it also does not contain the Web host page itself: `assets/live2d/index.html` and `assets/live2d/vendor/live2dcubismcore.min.js` must both be supplied by the builder under the applicable licence. When they are missing the desktop renderer reports a precise "host not installed" error instead of opening a WebView that is guaranteed to 404. Never commit or vendor the Core or complete Cubism SDK into a public repository.

Official resources and terms:

- Live2D website: <https://www.live2d.com/en/>
- Live2D Proprietary Software License Agreement: <https://www.live2d.com/eula/live2d-proprietary-software-license-agreement_en.html>
- Live2D Open Software License Agreement: <https://www.live2d.com/eula/live2d-open-software-license-agreement_en.html>

On the verified PLK110/SM8850/API 36 device, Mao rendered on the Adreno 840 and continued animating. Two sampled frames differed in 18.113% of stage pixels; graphics statistics reported 653 frames, 0.46% jank, and a 3 ms GPU median. This does not substitute for acceptance testing on other drivers or models.

## Verification

Reproduce every gate locally with the same command order as CI:

```powershell
git clone https://github.com/blueokanna/Talk2u.git; cd Talk2u
pwsh tools/run_quality_checks.ps1        # -SkipRust / -SkipFlutter / -SkipAndroid
```

That script runs `cargo fmt --check`, `cargo clippy --all-targets -- -D warnings`, `cargo test --all-targets`, `flutter pub get`, `dart format --output=none --set-exit-if-changed lib test`, `flutter analyze lib test`, `flutter test --no-pub`, the desktop avatar frame gate, the Python host tooling tests, and `:app:testDebugUnitTest`. The same jobs are defined in `.github/workflows/quality.yml` and run on every push, pull request and manual dispatch.

Local regressions passed 317 Flutter, 41 Android JVM, 215 Rust, 3 Node and 26 Python tests. Two Rust tests were ignored. Flutter tests cover observation consent, continuation, capture recovery, playback permission, stale replies and stage clipping. The APK passed static 16 KB ELF and ZIP alignment checks. Execution on a 16 KB device still needs verification.

Localization is enforced end to end: the Dart guard test scans all of `lib/` except the language-data modules, and the native diagnostics in `MainActivity`, `OnDeviceLlmRuntime`, `OnDeviceModel`, `ModelStore` and `Chipset` are English, with `live2d_import_failed`, `invalid_*`, `activity_destroyed` and `qwen3_import_*` mapped to ARB strings. The only Chinese left in Kotlin is the `moc3` parameter name `嘴巴开合`, which is model metadata carrying an explanatory comment.

Two CI details matter. The Gradle wrapper (`gradlew`, `gradlew.bat`, `gradle-wrapper.jar`) is committed on purpose: Flutter only regenerates it during a full build, which needs the licensed SDKs, so `android/.gitignore` un-ignores it. The Android job also writes `android/local.properties` (`sdk.dir` plus `flutter.sdk`) because Flutter only writes that file during `flutter build`.

The workflow pins Flutter to `3.47.9` because the analyzer rule set changes across stable releases, and it installs `platforms;android-36` with the runner's own `sdkmanager` instead of bootstrapping the SDK. Analyzer diagnostics are re-emitted as `::error::` annotations, because job logs of a public repository require authentication while annotations are readable by anyone.

Automated checks cannot prove: third-party account quotas, regional network, model permissions, real QNN execution, audio latency, or thermal behaviour.

Real-device acceptance must include:

- Verify the NNAPI device list does not classify a CPU device as acceleration.
- Run one real Qwen generation and require `activeBackend=geniex-qairt-npu` with `activeBackendVerified=true`; a loaded backend alone is insufficient.
- Run a real MOSS synthesis, require the HTP stages to report `QNN_HTP` with CPU EP fallback disabled, validate the WAV, and confirm playback. The reported plan must keep sampler/codec on `ORT_CPU`.
- Verify `女生：（哈哈大笑）你说的太好了！` speaks only the dialogue and triggers a happy cue.
- Run at least 20 call turns, then end the call and confirm microphone capture and playback stop.
- Confirm the actual Live2D backend is `Cubism Native OpenGL ES`, the renderer is not software, and `frameCount` increases.
- Test airplane-mode STT, TTS, LLM, and Cubism assets separately; each requires its local asset to be present.
- Measure temperature, audio latency, memory, and battery drain on every release target.

Measured on PLK110 on 2026-11-16: a cold start does not crash; the MOSS ZIP import validates all 13 files; MOSS synthesis returns `QNN_HTP(prefill,decode)+ORT_CPU(sampler,codec)`; Qwen3 reports `Qualcomm QNN HTP/NPU (verified)` after the first real generation, and English, Chinese, and regenerate turns all return non-empty text.

## Claims That Must Not Be Made

- Do not claim QNN from an API symbol, library presence, or provider enumeration.
- Do not claim that the default ONNX Runtime AAR contains QNN EP.
- Do not claim direct Huawei HiAI DDK integration.
- The PLK110 reports 4096-byte pages. Audio quality, sustained thermals, battery consumption and long calls need separate measurements. Huawei Mate 10 Pro has yet to be tested.
- Do not label QAIRT/NNAPI enumeration as execution proof.
- Desktop TTS and continuous offline calls are pending. Windows local LLM measurements cover CUDA and CPU.
- Do not claim the native Vulkan probe is the actual Live2D renderer; Android currently uses Cubism Native OpenGL ES.
- Do not claim that Cubism Core is legally bundled with the public repository.
- Do not claim front-camera face detection proves a real person, liveness or identity; it reports face presence and position only.
- Do not claim the repository ships a Windows/Linux Live2D Web host; `assets/live2d/` must be supplied under the applicable licence.
- Do not claim 16 KB page support was validated on hardware; only ELF/ZIP layout checks ran here, on a 4 KB device.

The UI reports backend and deployment errors. The GGUF runtime can fall back to CPU. The QAIRT bundle and the MOSS QNN deployment require compatible HTP hardware.
