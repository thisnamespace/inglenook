# A local voice engine: plan

Written 26 Dec 2026, for the queue row "A better voice, and voices people make". Nothing here is built yet. It covers the licences, the ways to run Kokoro-82M on an iPhone and a Mac with no server, how it fits the rules in `AGENTS.md`, and a build plan. Figures marked "measured by others" come from the pages cited; figures marked "estimate" are ours and must be measured on the phones before we rely on them.

The core types are on `origin/feat/made-voices` (`BuiltInVoice`, `VoiceAccent`, `MadeVoice`, `MadeVoice.style(from:)`, `MadeVoice.starters`). This plan builds on them and doesn't change them.

## In short

- **Recommendation**: run Kokoro-82M through **Core ML**, Apple's own framework, with the model converted at build time and bundled in the app. Write the text-to-phoneme step ourselves in Swift from misaki's Apache-2.0 dictionaries, with no espeak-ng. Add no runtime package: no ONNX Runtime, no MLX, no FluidAudio. Apple's voices stay as the fallback and a choice.
- **What we can't ship**: espeak-ng (GPL-3.0), and so anything that links it: the `phonemizer` path in kokoro-onnx, sherpa-onnx's Kokoro front end, and kokoro-ios's commented-out espeak option. GPL code in an App Store app is the GNU Go and VLC problem of 2010 and 2011.
- **What needs notices in the app**: the Apache-2.0 licence and a "changed by Inglenook" line for the Kokoro weights and voices, misaki's dictionaries, and the small BART fallback model if we use it. We have no acknowledgements screen yet, so one is part of the work.
- **Size**: Kokoro v1.0 is 326 MB at full precision as ONNX, 163 MB at fp16 and 92.4 MB at 8 bits. The queue's figures are right. The 16 English voices are about 0.5 MB each. Aim for about 90 to 170 MB added, decided by listening (step 3).

## 1. Licences and notices

| Part | Licence | Ships in an App Store app? | Notice needed |
| --- | --- | --- | --- |
| Kokoro-82M weights (`kokoro-v1_0.pth`, 327 MB) and the 54 voice packs, including `bf_emma` and `af_heart` | Apache-2.0 ([model card](https://huggingface.co/hexgrad/Kokoro-82M)) | Yes | Yes: licence text, and a line that we converted and compressed it (Apache-2.0 section 4) |
| Kokoro's Python code ([hexgrad/kokoro](https://github.com/hexgrad/kokoro)) | Apache-2.0 | We don't ship it; we may port its chunking logic | Yes, if we port code |
| misaki, the G2P library ([hexgrad/misaki](https://github.com/hexgrad/misaki)), with `us_gold`, `us_silver`, `gb_gold`, `gb_silver` (about 3 MB each) | Apache-2.0 | Yes | Yes |
| misaki's espeak fallback (`espeak.EspeakFallback`) | Calls espeak-ng | **No** | n/a |
| espeak-ng ([espeak-ng/espeak-ng](https://github.com/espeak-ng/espeak-ng)) and `phonemizer` | GPL-3.0 | **No** | n/a |
| BART G2P fallback, 752k parameters, 3 MB each for US and GB ([PeterReid/graphemes_to_phonemes_en_us](https://huggingface.co/PeterReid/graphemes_to_phonemes_en_us), and `_gb`) | Apache-2.0 | Yes | Yes |
| MisakiSwift ([mlalma/MisakiSwift](https://github.com/mlalma/MisakiSwift)) | Apache-2.0 | Yes, but see section 2 | Yes |
| kokoro-ios / KokoroSwift ([mlalma/kokoro-ios](https://github.com/mlalma/kokoro-ios)) | MIT | Yes, but see section 2 | Yes |
| MLX Swift ([ml-explore/mlx-swift](https://github.com/ml-explore/mlx-swift)) | MIT, with an `ACKNOWLEDGMENTS.md` | Yes | Yes |
| ONNX Runtime ([microsoft/onnxruntime](https://github.com/microsoft/onnxruntime)) | MIT, with a long `ThirdPartyNotices.txt` | Yes | Yes, the whole notices file |
| FluidAudio ([FluidInference/FluidAudio](https://github.com/FluidInference/FluidAudio)) and its Core ML Kokoro packages | Apache-2.0, with a `ThirdPartyLicenses` folder | Yes | Yes |
| kokoro-coreml ([mattmireles/kokoro-coreml](https://github.com/mattmireles/kokoro-coreml)) | Apache-2.0 | Yes | Yes |
| CMUdict, if we use it to check or fill the lexicon | BSD-style | Yes | Yes |

Three things to know beyond the table:

1. **misaki's silver dictionaries were made with espeak-ng.** Its author says the `_gold` dictionaries came from IPA datasets filtered by his own rules, and the `_silver` ones from running `espeak-ng 1.52` over a public word list, then filtering them against gold ([misaki issue #51](https://github.com/hexgrad/misaki/issues/51)). The files are published as Apache-2.0, and the usual reading is that a program's output isn't covered by its licence. But the pronunciations come from espeak-ng's GPL rule files, and that is a grey area. Dropping the silver files costs the less common words, which the BART fallback then guesses. This is a question for Michael (Q2). Others have asked the same thing ([MisakiSwift issue #30](https://github.com/mlalma/MisakiSwift/issues/30)) and one project plans to swap misaki's lexicon for CMUdict.
2. **Kokoro's training data** included public-domain audio, permissively licensed audio and "synthetic audio from closed TTS providers", per its model card. Two sets are CC BY (Koniwa, SIWIS), but only the Japanese and French voices use them ([VOICES.md](https://huggingface.co/hexgrad/Kokoro-82M/blob/main/VOICES.md)); none of the 16 English voices in `BuiltInVoice` carries a CC BY credit. Whether the closed providers' terms allowed training on their output is a matter between them and Kokoro's author, not a term passed on to us. We still credit the model and its author.
3. **No voice here is a copy of a real person's voice from a recording we hold**, and a mix of the built-in voices isn't either. The queue's rule stands: no cloning, Apple's Personal Voice does that with the person's say.

**Can't go in the app**: espeak-ng and anything linking it. **Needs notices**: everything else in the table that we ship.

## 2. Ways to run it on iOS 27 and macOS with no server

The oldest iPhones that run iOS 27 are the iPhone 11 and the iPhone SE (2nd generation), both A13; the list is the same as iOS 26's ([Macworld](https://www.macworld.com/article/1811287/which-version-of-ios-can-my-iphone-run.html), [appcompat.net](https://appcompat.net/articles/ios-27-device-compatibility-checklist-2026)). The iPhone 11 has 4 GB of memory and the SE 3 GB, so the SE is the phone to measure memory on.

Kokoro takes at most 510 phonemes a pass ([`model.py` line 130](https://github.com/hexgrad/kokoro/blob/main/kokoro/model.py), [`pipeline.py`](https://github.com/hexgrad/kokoro/blob/main/kokoro/pipeline.py)) and sounds best at 100 to 200 ([VOICES.md](https://huggingface.co/hexgrad/Kokoro-82M/blob/main/VOICES.md)). It has a `speed` input but no pitch input.

### a. ONNX Runtime

- **Package**: Microsoft's Swift package (`microsoft/onnxruntime-swift-package-manager`) returns 404 today, and the install page lists only CocoaPods (`onnxruntime-c`, `onnxruntime-objc`) for iOS ([install page](https://onnxruntime.ai/docs/install/)). What's left are repackaged binaries from strangers ([Trickfest](https://github.com/Trickfest/ONNXRuntimeAppleArtifacts), [im-noon](https://github.com/im-noon/onnxruntime-ios/releases/tag/1.32.0)) or building it ourselves. A prebuilt binary from an unknown publisher is the worst supply-chain choice of the four.
- **Size added**: the runtime xcframework is about 40 MB as an archive (1.24.2, all slices), less once thinned for one device; a minimal build with only Kokoro's operators adds about 4.2 MB on arm64 ([im-noon 1.32.0](https://github.com/im-noon/onnxruntime-ios/releases/tag/1.32.0)). The model is 326, 163 or 92.4 MB ([onnx-community/Kokoro-82M-v1.0-ONNX](https://huggingface.co/onnx-community/Kokoro-82M-v1.0-ONNX)).
- **Speed**: on an M2 CPU, 1,560 ms for 7.6 s of audio, against 140 ms for MLX ([kokoro issue #410](https://github.com/hexgrad/kokoro/issues/410)); turning on its Core ML provider gave Kokoro no gain ([Xybrid](https://www.xybrid.ai/blog/onnx-runtime-6x-faster-apple-silicon-coreml)). No iPhone figures were found. Estimate: first word about 1 s on an iPhone 17 Pro and 2 to 4 s on an iPhone 11, with 400 to 700 MB of memory at fp32.
- **macOS**: yes. **Simulator**: yes, on the CPU.

### b. MLX Swift, through kokoro-ios

- **Package**: kokoro-ios (MIT) with MisakiSwift (Apache-2.0), MLXUtilsLibrary (Apache-2.0) and mlx-swift (MIT). G2P is MisakiSwift: gold and silver dictionaries plus the BART fallback, with Apple's NaturalLanguage for part-of-speech tags and no espeak-ng (espeak was removed after [issue #13](https://github.com/mlalma/kokoro-ios/issues/13)).
- **Upkeep**: last change 10 Jan 2026. It pins `mlx-swift` to exactly 0.30.2, which fails to link with the iOS 26 and 27 SDKs and, built another way, has made static instead of speech on an iPhone ([issue #30](https://github.com/mlalma/kokoro-ios/issues/30), [#29](https://github.com/mlalma/kokoro-ios/issues/29)). An open report describes up to 4.7 s of hiss before some sentences, a rare loud burst, and MLX's cache growing to 3.2 GB without manual clearing ([#41](https://github.com/mlalma/kokoro-ios/issues/41)). MLX aborts in the simulator, so the voice can't be tested without a device ([#37](https://github.com/mlalma/kokoro-ios/issues/37)). Both packages are built as dynamic libraries.
- **Size added**: the model as fp32 safetensors (327 MB), MisakiSwift's resources (about 19 MB), and MLX (a few MB plus its Metal library).
- **Speed and memory, measured by others**: about 3.3 times real time on an iPhone 13 Pro ([README](https://github.com/mlalma/kokoro-ios)); peak 3,192 MB on an iPhone 15 Pro Max for 27 s of audio, and out of memory at 30 s on a 4 GB iPhone 12 Pro ([kokoro-coreml](https://huggingface.co/mattmireles/kokoro-coreml)). An iPhone 11 or SE would need short chunks and still risk the memory watchdog.
- **Rule 5**: MLX makes some Metal kernels from source while it runs. That is GPU code made on the device, not code downloaded, but it is "generated code" on a strict reading, and it is a fourth framework doing something our hardened-process entitlements may not like.
- **macOS**: yes.

### c. Core ML, converted at build time

- **How**: convert the PyTorch weights with coremltools into a few fixed-length pieces (the text encoder, the prosody predictor and the decoder, padded to length buckets), and put the `.mlpackage` files in the app target. Xcode compiles them to `.mlmodelc` at build time. Weight sharing across buckets (Core ML's multifunction models) keeps one copy of the weights. Two Apache-2.0 conversions exist to learn from or start with: [FluidInference/kokoro-82m-coreml](https://huggingface.co/FluidInference/kokoro-82m-coreml), used by FluidAudio, and [mattmireles/kokoro-coreml](https://huggingface.co/mattmireles/kokoro-coreml), whose starter bundle is 210 MB.
- **No package**: Core ML is part of the system, so nothing is added to `Package.resolved`. We write the Swift around it ourselves: about the same amount as kokoro-ios's Swift, minus the model itself.
- **Speed and memory, measured by others** (warm, token ids in, audio out): iPhone 15 Pro Max (A17 Pro) 62 ms for 3 s of audio, 156 ms for 10 s, 319 ms for 30 s at a peak of 1,338 MB; iPhone 12 Pro (A14) 98 ms for 3 s, 186 ms for 10 s, 480 ms for 30 s at 831 MB ([kokoro-coreml](https://huggingface.co/mattmireles/kokoro-coreml)). A Chinese Kokoro conversion runs at 28 to 35 times real time in 121 to 182 MB on an iPhone 17 Pro ([twn39](https://huggingface.co/twn39/Kokoro-82M-v1.1-zh-CoreML)). The Neural Engine compiler on A14 and A17 Pro iPhones refuses the all-Neural-Engine plan that Macs run, so phones need some stages on the CPU. On the Mac, FluidAudio saw MPSGraph abort with "JIT not supported" when the LSTM stages ran on the GPU, and keeps them off it on OS 27 ([Benchmarks](https://github.com/FluidInference/FluidAudio/blob/main/Documentation/TTS/Benchmarks.md), [KokoroAne](https://github.com/FluidInference/FluidAudio/blob/main/Documentation/TTS/KokoroAne.md)).
- **Estimate for us**: with a first chunk of about 150 phonemes (about 8 s of speech), the first word after the model is loaded in about 0.2 s on an iPhone 17 Pro and 0.5 to 1 s on an iPhone 11 or SE, with 200 to 500 MB in use while speaking. Loading the model the first time after an update costs a few seconds while Core ML specialises it, so load it in the background when Ask opens, not on Speak.
- **Size added**: about 165 MB at fp16, about 85 to 95 MB at 8 bits, plus 8 MB for 16 voices and about 12 MB of dictionaries (6 MB without the silver files).
- **macOS**: yes, on macOS 26 (our Mac floor). **Simulator**: yes, on the CPU, so UI tests can speak.

### d. Core AI

Apple's new framework in iOS 27 for neural models, the successor to Core ML for them ([Core AI docs](https://developer.apple.com/documentation/CoreAI), [InfoQ](https://www.infoq.com/news/2026/06/apple-core-ai-wwdc/)). It converts PyTorch with `coreai-torch` and specialises the model on the device. It is the likely long-term home, but ahead-of-time compilation only covers A17 Pro iPhones and later, we haven't confirmed it runs on an A13, and our Mac target is macOS 26. Plan: Core ML now, behind the engine protocol, and look again when the Mac floor reaches 27.

### e. Existing Swift ports

| Port | Runtime | Licence | Upkeep | Verdict |
| --- | --- | --- | --- | --- |
| kokoro-ios (KokoroSwift) | MLX | MIT | Last change Jan 2026, build breaks with current SDKs, open audio bugs | Not as a dependency. Read for the pipeline. |
| MisakiSwift | MLX (for the BART fallback) | Apache-2.0 | Last change Jun 2026 | Port the lexicon logic, not the package (it pulls in MLX) |
| FluidAudio | Core ML | Apache-2.0 | Very active (Dec 2026), 3.4k stars | Not as a dependency: it downloads models from Hugging Face by default, so it carries `URLSession` code we'd never call, and it is a large audio library for one feature. Borrow pieces with credit. |
| kokoro-coreml | Core ML | Apache-2.0 | Active (Dec 2026), small | Same: read and borrow with credit |
| sherpa-onnx | ONNX Runtime | Apache-2.0, but builds espeak-ng in | Very active | No: GPL through espeak-ng |

## 3. English text to phonemes, British and American, without GPL code

| Option | Quality | Notes |
| --- | --- | --- |
| misaki gold dictionaries (about 90,000 US entries), with part-of-speech choice for words like "read" and "lead" | Best: what Kokoro was trained on | Apache-2.0. British and American files. |
| plus misaki silver | Wider coverage | Made with espeak-ng output (section 1). Michael's call. |
| plus the BART fallback for words in neither | Fair: right for most plain words, wrong on some ("Wednesday" gets a d, "colonel" an extra syllable), poor on initialisms ([FluidAudio G2P notes](https://github.com/FluidInference/FluidAudio/blob/main/Documentation/TTS/KokoroEnglishG2P.md)) | Apache-2.0, 3 MB each. Run through Core ML. Spell all-capital words of 2 to 5 letters letter by letter before reaching it. |
| CMUdict | Good American coverage, no British | BSD-style. Useful to check gold, not needed to ship. |
| Our own small list | Exact for the words that matter to us | "Inglenook", "Ingle", and the family's names typed in Settings, People (rule 6: the user can see and change them) |
| espeak-ng | Good coverage | **GPL-3.0. Not usable.** |

Parts of speech come from Apple's NaturalLanguage (`NLTagger`), on the device, as MisakiSwift does. Numbers, times and money are turned into words before lookup; the wording ("half five") is set by the answer, not by this step.

Accent is the dictionary, not the voice: `VoiceAccent.british` reads `gb_*`, `.american` reads `us_*`. So "Emma with an American accent" works, which `MadeVoice` already allows.

## 4. How it fits the rules

- **Rule 1**: the model, voices and dictionaries are in the app bundle. Nothing is fetched, and speaking sends nothing. Not a channel, so nothing is added to `ConnectorManifest`, and the README's "What it reads, writes and sends" table gains a line saying the voice is made on the device and sends nothing. No On-Demand Resources and no Background Assets: those would be a download channel, and Michael has said bundled.
- **Rule 2**: no new network code. `RepositoryRulesTests.onlyTheGuardReachesTheNetwork` only looks at our folders, so a dependency with `URLSession` in it would pass the test and still break the rule. That is one more reason to add no package.
- **Rule 5**: a bundled model file is data, and Core ML is the system's code. Core ML compiles the model for the device the first time, which is Apple's framework at work, as with Metal shaders, not code we download or make. A model or runtime downloaded after install would break the rule, and so would a voice pack shaped as code. Voice packs are plain numbers. Extend `nothingRunsDownloadedOrGeneratedCode` to fail if `MLModel.compileModel(at:)` is called on anything outside `Bundle.main`.
- **Rule 6**: a made voice is kept in the vault and listed in Settings, Voice (on `feat/made-voices`). The audio itself is never written to disk: it lives in memory while it plays. The names list in our own pronunciation list is read from People, not copied.
- **Rule 9**: the engine lives in `Shared/Voice/`, with `#if os(iOS)` round the audio session, as `AnswerSpeaker` already does.
- **Rule 10**: check-in voice clips (`CheckInClipStore`) could later use the Kokoro voice. Same rules as today: no more than the briefing level, deleted with the check-in.
- **Rule 12**: speaking stays optional. With no model, or on a phone that's too slow, Apple's voice speaks.
- **A new Swift package** is a supply-chain choice for Michael. This plan needs none. The ONNX and MLX routes would need one, and the ONNX route needs a binary from a third party.

## 5. Recommendation and build plan

**Core ML, our own Swift around it, misaki's dictionaries, no new package.** It is the only route that is fast and small enough for an iPhone 11 or SE, runs in the simulator, builds for macOS 26, adds no third-party runtime, and keeps all code in the repository where the rule tests can see it.

### Steps

1. **Engine protocol** in `Shared/Voice/SpeechEngine.swift`:

   ```swift
   protocol SpeechEngine: AnyObject {
       var isAvailable: Bool { get }
       /// Speaks the whole answer as one passage. Levels feed the ember.
       func speak(_ text: String, voice: SpokenVoice, levels: @escaping @Sendable (Double) -> Void) async throws
       func stop()
   }
   enum SpokenVoice { case system(identifier: String?), made(MadeVoice), builtIn(BuiltInVoice) }
   ```

   `SystemSpeechEngine` wraps today's `AnswerSpeaker` code. `KokoroEngine` is the new one. `AnswerSpeaker` picks the engine from the saved choice and falls back to the system one if Kokoro can't load, is too slow on this phone, or throws; a fallback is quiet and logged, never shown as an error.

2. **One passage.** Today's `SpeechPacing.sentences` speaks sentence by sentence, which sounded flat. For Kokoro: phonemise the whole answer, then cut it only where it must, at the 510-phoneme limit, preferring a paragraph end, then `.!?`, then `:;`, then a comma (Kokoro's own `waterfall_last` order). Make the first chunk short, about 100 to 200 phonemes, so the first word comes quickly; make the next while the first plays, and schedule every buffer on one `AVAudioPlayerNode` with no gap added. For Apple's voice: one `AVSpeechUtterance` for the whole answer, still through `write(_:toBufferCallback:)` so the ember follows the sound. Put the cutting in `InglenookCore` (`SpeechChunker`) so it is tested on Linux.

3. **Convert and choose the size.** A script in `scripts/` (Python, run on the Mac, never in the app) converts `kokoro-v1_0.pth` to Core ML at fp16 and at 8 bits, with buckets of 64, 128, 256 and 512 phonemes, and writes the voices as raw `Float32` files (510 x 256 each, from the `.pt` packs). Record the source file's SHA-256 (`496dba11...`) and each voice's from VOICES.md, and check them in the script. Listen to both sizes with Michael before choosing. The model files don't go in git if they are over GitHub's limits: the script makes them, and CI either runs it or fetches them from a pinned release. That fetch is a build step, never the app.

4. **Text to phonemes** in a new pure-Swift target, `InglenookSpeech`, in `Package.swift`, so it builds and tests on Linux: number and time words, the misaki lexicon lookup with part-of-speech choice, initialisms, our own pronunciation list, and the vocabulary that turns phonemes into Kokoro's token ids. The BART fallback is Core ML, so it sits in `Shared/Voice/` behind a protocol, with a "spell it out" stand-in on Linux.

5. **The engine.** `KokoroEngine` loads the compiled models once, in the background, when Ask or Settings, Voice opens, and unloads on a memory warning and when Inglenook locks. It picks each voice's style row by chunk length, mixes made voices with `MadeVoice.style(from:)`, passes `pace` as Kokoro's `speed`, and applies `pitch` with an `AVAudioUnitTimePitch` (0.92 to 1.08 is about -144 to +133 cents). Compute units: CPU and Neural Engine, not the GPU, until measured otherwise.

6. **Measure on phones** before turning it on: time to the first word and peak memory on an iPhone 17 Pro, an iPhone 11 and an iPhone SE (2nd generation), with `xctrace` and the Core ML instrument. If an A13 phone takes over 1.5 s to the first word or goes over 600 MB, default it to Apple's voice there and say so in Settings, Voice.

7. **Settings, Voice**: Emma (British) and Heart (American) as the two headline voices, Apple's voices below as "Voices on this iPhone", and later the "Make a voice" screen on `MadeVoice.starters`. A Hear button on each. An acknowledgements page in Settings, About, with every licence from section 1.

8. **The Mac**: same engine, same files. Check the app's size and the hardened-runtime entitlements still pass.

### What to test

- **Linux (`swift test`)**: the chunker never passes 510 phonemes, never drops or repeats a word, cuts at the best place, and gives a short first chunk; the lexicon gives the right British and American forms for a fixed list (tomato, schedule, garage, water, Tuesday, half past five); part of speech picks "read" and "lead" right; initialisms are spelt out; numbers and times become words; token ids match Kokoro's vocabulary; a made voice's mix sums correctly.
- **Rule tests**: no `URLSession` or network word in the new folders; no `compileModel` on a file outside the bundle; every bundled model, voice and dictionary file has a notices entry and a pinned SHA-256.
- **App**: the engine falls back to Apple's voice when the model is missing, fails to load or throws mid-answer; Stop stops within 100 ms; a new answer cancels the old; the ember moves; audio is never written to disk; the model unloads on lock and on a memory warning; nothing is spoken while VoiceOver is speaking unless asked.
- **Sound, on a device**: round trip each starter voice through the on-device speech recogniser and check the words come back, which catches hiss, silence and bursts without storing golden audio; listen by ear to a set of invented answers.
- **UI**: `scripts/ui-tests.sh audit` on Settings, Voice and Make a voice at the largest text size, light and dark.

## Questions for Michael

1. **Runtime**: Core ML with our own Swift and no new package, as recommended? Or a package (kokoro-ios with MLX, FluidAudio, or ONNX Runtime from a third-party build), each a supply-chain yes.
2. **misaki's silver dictionaries** were made from espeak-ng's output. Ship them (wider coverage, a grey licence area) or leave them out (gold plus the BART fallback)?
3. **Size**: about 165 MB (fp16) or about 90 MB (8 bits) added to the app, chosen by ear? And may Inglenook's download go over 200 MB, where iOS asks before downloading over mobile data?
4. **Borrowing**: may we start from an Apache-2.0 Core ML conversion (FluidInference or kokoro-coreml) with credit, or convert from Kokoro's weights ourselves?
5. **Oldest phones**: if an iPhone 11 or SE is too slow, is Apple's voice as their default acceptable?
6. **Notices**: an acknowledgements page in Settings, About, listing the licences?
7. **Which voices to bundle**: all 16 in `BuiltInVoice` (about 8 MB), or fewer? Several are graded D by Kokoro's author (bf_alice, bf_lily, bm_daniel, am_echo).

## Sources

- [hexgrad/Kokoro-82M model card](https://huggingface.co/hexgrad/Kokoro-82M) and [VOICES.md](https://huggingface.co/hexgrad/Kokoro-82M/blob/main/VOICES.md)
- [hexgrad/kokoro](https://github.com/hexgrad/kokoro), [hexgrad/misaki](https://github.com/hexgrad/misaki), [misaki issue #51](https://github.com/hexgrad/misaki/issues/51), [kokoro issue #410](https://github.com/hexgrad/kokoro/issues/410)
- [onnx-community/Kokoro-82M-v1.0-ONNX](https://huggingface.co/onnx-community/Kokoro-82M-v1.0-ONNX), [thewh1teagle/kokoro-onnx](https://github.com/thewh1teagle/kokoro-onnx)
- [ONNX Runtime install](https://onnxruntime.ai/docs/install/), [Trickfest/ONNXRuntimeAppleArtifacts](https://github.com/Trickfest/ONNXRuntimeAppleArtifacts), [im-noon/onnxruntime-ios](https://github.com/im-noon/onnxruntime-ios/releases/tag/1.32.0), [Xybrid on ONNX and Core ML](https://www.xybrid.ai/blog/onnx-runtime-6x-faster-apple-silicon-coreml)
- [mlalma/kokoro-ios](https://github.com/mlalma/kokoro-ios) and its issues [#13](https://github.com/mlalma/kokoro-ios/issues/13), [#29](https://github.com/mlalma/kokoro-ios/issues/29), [#30](https://github.com/mlalma/kokoro-ios/issues/30), [#37](https://github.com/mlalma/kokoro-ios/issues/37), [#41](https://github.com/mlalma/kokoro-ios/issues/41); [mlalma/MisakiSwift](https://github.com/mlalma/MisakiSwift) and [issue #30](https://github.com/mlalma/MisakiSwift/issues/30); [ml-explore/mlx-swift](https://github.com/ml-explore/mlx-swift)
- [PeterReid/graphemes_to_phonemes_en_us](https://huggingface.co/PeterReid/graphemes_to_phonemes_en_us)
- [FluidInference/FluidAudio](https://github.com/FluidInference/FluidAudio), its [Kokoro ANE](https://github.com/FluidInference/FluidAudio/blob/main/Documentation/TTS/KokoroAne.md), [Benchmarks](https://github.com/FluidInference/FluidAudio/blob/main/Documentation/TTS/Benchmarks.md) and [English G2P](https://github.com/FluidInference/FluidAudio/blob/main/Documentation/TTS/KokoroEnglishG2P.md) notes
- [mattmireles/kokoro-coreml](https://huggingface.co/mattmireles/kokoro-coreml), [twn39/Kokoro-82M-v1.1-zh-CoreML](https://huggingface.co/twn39/Kokoro-82M-v1.1-zh-CoreML)
- [espeak-ng](https://github.com/espeak-ng/espeak-ng) (GPL-3.0); the GPL and the App Store: [9to5Mac on VLC](https://9to5mac.com/2011/01/07/vlc-for-ios-removed-from-the-app-store/), [The Register on GNU Go](https://www.theregister.com/2010/05/27/gnu_go_fsf_apple_itunes/)
- iOS 27 devices: [Macworld](https://www.macworld.com/article/1811287/which-version-of-ios-can-my-iphone-run.html), [appcompat.net](https://appcompat.net/articles/ios-27-device-compatibility-checklist-2026)
- Apple: [Core AI](https://developer.apple.com/documentation/CoreAI), [Compiling Core AI models ahead of time](https://developer.apple.com/documentation/CoreAI/compiling-core-ai-models-ahead-of-time), [Core ML](https://developer.apple.com/documentation/CoreML); [InfoQ on Core AI](https://www.infoq.com/news/2026/06/apple-core-ai-wwdc/)
