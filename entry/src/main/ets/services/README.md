# 涟读 platform services

Target and compatible SDK: **26.0.0**. Production code imports no ArkUI UI module. The only AbilityKit import is `common.Context`.

## Public APIs

```ts
HttpClient.request(url: string, method: 'GET' | 'POST',
  body: string = '', apiKey: string = ''): Promise<string>
FeedService.fetch(feed: Feed): Promise<ParsedFeed>
LibraryRepository.constructor(context: common.Context)
LibraryRepository.load(): Promise<Snapshot>
LibraryRepository.save(snapshot: Snapshot): Promise<void>
SecretVault.constructor(context: common.Context)
SecretVault.read(): Promise<string>
SecretVault.write(key: string): Promise<void>
SecretVault.clear(): Promise<void>
AiService.constructor(vault: SecretVault)
AiService.models(settings: AiSettings): Promise<string[]>
AiService.summarize(article: Article, settings: AiSettings): Promise<string>
AiService.translate(article: Article, settings: AiSettings,
  onProgress?: (done: number, total: number) => void): Promise<string[]>
```

`HttpClient` also exports `MAX_RESPONSE_BYTES` (2097152). `ServiceError` exports application-owned `code` and a safe Chinese `message`. Native errors and response bodies are never attached to these errors or logged.

## Network and redirects

Only absolute HTTPS URLs without embedded credentials or fragments are accepted. Requests use typed fixed-name header interfaces, a 15-second connection timeout, a 45-second native read timeout, native `maxLimit` of 2 MiB, and a second UTF-8 byte check before returning text. Request bodies are limited to 256 KiB. Native timeouts are not an application-wide deadline for an entire multiparagraph translation. HTTP non-2xx, timeout, oversized response, and malformed response fail explicitly. Each native HTTP task is destroyed in `finally`.

**Every redirect is disabled with `maxRedirects: 0`**, including unauthenticated feeds and same-origin redirects. No manual redirect follow-up is performed, so Authorization cannot be forwarded to a redirect target. A redirecting feed/provider must be configured with its final HTTPS address. This control was added in API 23; the service must not be backported to API 12 by simply dropping that option. NetworkKit's normal platform TLS verification is retained. No TLS bypass, custom trust callback, cookie reuse, request logging, automatic retry, or proxy credential is configured. Module permission `ohos.permission.INTERNET` is required in the parent-owned module manifest.

## Persistence and recovery

Preferences store name is `ripple_library_v1`, key `snapshot`. The snapshot is at most 2 MiB **UTF-8 JSON**, 200 feeds, 2000 articles, 512 paragraphs/translations per article, 262144 UTF-16 code units per body paragraph/translation, and 65536 per summary. Finite timestamps across the full JavaScript Date range (including pre-1970 dates) are accepted. Font size must be 12–36. Snapshot version must be 1. IDs must be unique; article feed IDs must exist unless the article is starred (favorites survive unsubscribe). Translations must be empty or have the same count as original paragraphs. Declared fields are copied into a fresh model, dropping undeclared JSON properties rather than persisting them.

The current official API 26 Preferences contract specifies `MAX_VALUE_LENGTH` **16 MiB**, confirmed in both API docs and the SDK declaration. This implementation also checks the native constant before writing. Historical platform versions with a smaller value are unsupported and fail explicitly; no silent splitting or partial write occurs.

Load and save operations share a process-wide queue. Save captures a detached snapshot before entering the queue and resolves only after `put` and `flush` complete. The queue is not poisoned by a rejected operation. Preferences is not multi-process safe: access this repository from one application process only. A flush failure is reported as uncertain durability; preferences is not a transactional database and this layer does not claim power-loss atomicity or roll back a native failed flush.

An absent key yields `createDefaultSnapshot()`. Present but malformed, oversized, unsupported-version or invalid-schema data throws and **blocks every later save for the lifetime of the process**, including saves made without first loading. Raw stored bytes are not replaced, cleared, or deleted. Recovery requires a deliberate external restore/export/reset flow and a process restart; this API intentionally does not expose a destructive reset. A load error must not be handled by saving a default snapshot. Oversized libraries reject save; this service never automatically evicts articles, especially favorites. The caller must keep unsaved changes visible and offer explicit cleanup.

## Secret storage

API keys exist only in ASSET under alias `ripple.reader.ai.api-key.v1`, never preferences. ASSET maps use the documented `asset.AssetMap = Map<Tag, Value>` with `SECRET`, `ALIAS`, `ACCESSIBILITY: DEVICE_UNLOCKED`, `SYNC_TYPE: NEVER`, and `CONFLICT_RESOLUTION: OVERWRITE`. `read` returns an empty string only for ASSET's documented NOT_FOUND code; other errors propagate as safe Chinese errors. `clear` is idempotent for NOT_FOUND. Writes and reads are serialized. Replacement does not delete the old key first. Failed secure storage never falls back to plaintext.

ASSET requires secrets smaller than 1024 bytes. Keys are therefore restricted to 1–1023 visible ASCII characters with no whitespace; clear via `clear()`, not `write('')`. Native byte buffers are zero-filled after use, but JavaScript strings and the native networking stack can retain in-memory copies. DEVICE_UNLOCKED is equivalent to powered-on access on a device with no screen-lock password, as documented by ASSET. The constructor accepts Context for app integration; ASSET itself scopes data to the calling application and does not accept Context. No persistent-uninstall or synchronization permission is requested.

## Explicit AI actions

Constructors are offline and do not read the vault. Invoke AI public methods **only from explicit user actions** after showing which configured provider receives the article/key; these service methods cannot detect UI consent. `models` sends the key to `/models` without article text. Summarize/translate send the key and supplied text only to `/chat/completions`. Base URL normalization preserves configured API paths and avoids duplicate `/models` or `/chat/completions` suffixes. Summary and translation use their separate configured models.

AI validates the entire source before sending any paragraph: 1–120 paragraphs, at most 8000 UTF-16 code units per paragraph and 60000 total including title. Content exceeding these limits fails; it is never silently truncated. Prompts treat article JSON as untrusted data rather than commands. Prompt instructions reduce, but cannot guarantee prevention of, model prompt injection or hallucination. Completion text is plain text and capped at 24000 code units. Truncated or filtered completions are rejected by the core protocol parser.

Translation sends one nonempty paragraph at a time sequentially, preserves empty paragraphs locally, reports 0..total progress, and returns a full aligned array only after all paragraphs succeed. Failures discard the local partial result; previous provider calls may already have consumed quota. There is no automatic retry, background AI execution, or network cancellation API. Callers should serialize user operations and assign returned translations only on success.

## Verification and official references

Run the SDK-independent mock behavior suite from repository root:

```sh
node entry/src/main/ets/services/test-services.mjs
```

It covers redirect refusal, HTTPS/header validation, cleanup, byte limits, HTTP/native error redaction, ASSET failure propagation, paragraph alignment and preflight limits, separate AI models, serialized saves, detached snapshots, starred orphan preservation, and non-destructive corrupt-cache handling. TypeScript transpilation and platform mocks are **not** an ArkTS compiler/native runtime verification. Build the API26 HAP in the parent CI and verify native ASSET, TLS, redirects, and preference durability on a HarmonyOS device.

Official OpenHarmony sources verified with `web_fetch` on 2026-11-28:

- [NetworkKit HTTP API, including maxRedirects (23+), maxLimit (11+), request, destroy and timeout](https://raw.githubusercontent.com/openharmony/docs/master/en/application-dev/reference/apis-network-kit/js-apis-http.md)
- [Official HTTP SDK declaration, including redirect range and meaning of zero](https://raw.githubusercontent.com/openharmony/interface_sdk-js/master/api/@ohos.net.http.d.ts)
- [ArkData Preferences API: getPreferences, has/get, put, flush and 16 MiB value limit](https://raw.githubusercontent.com/openharmony/docs/master/en/application-dev/reference/apis-arkdata/js-apis-data-preferences.md)
- [Official Preferences SDK declaration: MAX_VALUE_LENGTH is 16 MiB](https://raw.githubusercontent.com/openharmony/interface_sdk-js/master/api/@ohos.data.preferences.d.ts)
- [Chinese Preferences API confirming the 16 MiB limit](https://raw.githubusercontent.com/openharmony/docs/master/zh-cn/application-dev/reference/apis-arkdata/js-apis-data-preferences.md)
- [ASSET API and typed AssetMap examples, conflict overwrite, access/sync controls and NOT_FOUND](https://raw.githubusercontent.com/openharmony/docs/master/en/application-dev/reference/apis-asset-store-kit/js-apis-asset.md)
- [ArkTS util: TextEncoder.encodeInto and TextDecoder.create/decodeToString (12+)](https://raw.githubusercontent.com/openharmony/docs/master/en/application-dev/reference/apis-arkts/js-apis-util.md)
- [ArkTS url: URL.parseURL and HTTPS URL properties](https://raw.githubusercontent.com/openharmony/docs/master/en/application-dev/reference/apis-arkts/js-apis-url.md)
- [Official ArkTS migration constraints](https://raw.githubusercontent.com/openharmony/docs/master/en/application-dev/quick-start/typescript-to-arkts-migration-guide.md)
