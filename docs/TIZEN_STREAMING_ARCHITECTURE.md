# Mornye Tizen TV Streaming Architecture

## Overview

Mornye on Samsung Tizen TV operates as an **online-first music player**.
Users search for music and stream it immediately — no complete-track
downloads are required or supported by default on TV.

## Streaming flow

```
User selects a song
        │
        ▼
Music provider / extension receives playback request
        │
        ▼
Provider resolver obtains an authorized playable stream
        │
        ▼
Application receives StreamDescriptor:
  - providerId, trackId, title, artist, album
  - streamUri (playable streaming URL)
  - mimeType, authorizationHeaders (if required)
  - expiresAt (signed URL expiration)
  - isSeekable, supportedFormats
        │
        ▼
Playback controller validates the response
        │
        ▼
Tizen-native audio engine receives the stream
        │
        ▼
Engine connects directly to the remote source (HTTPS)
        │
        ▼
Audio buffered temporarily in memory (not persistent storage)
        │
        ▼
Playback starts without saving the complete track
```

## StreamDescriptor contract

Each provider exposes a consistent playback contract:

| Field | Description |
|-------|-------------|
| `providerId` | Identifier of the music provider extension |
| `trackId` | Provider-specific track identifier |
| `title` / `artist` / `album` | Track metadata for display |
| `streamUri` | Authorized HTTPS streaming URL |
| `mimeType` | Audio MIME type (e.g. `audio/mpeg`, `audio/mp4`) |
| `authorizationHeaders` | Headers required to access the stream (redacted in logs) |
| `expiresAt` | Signed URL expiration, if applicable |
| `isSeekable` | Whether seeking is supported |
| `supportedFormats` | Codecs the stream is available in |

## No-download mode (mandatory on Tizen TV)

When the user selects Play on Tizen TV:

- [x] Streaming starts immediately
- [x] No download workflow is invoked
- [x] No complete audio track is saved to disk
- [x] No audio is written to Music folders, app documents, or temp storage
- [x] Temporary memory buffers and native streaming buffers are used only
- [x] Disk usage remains stable during prolonged playback

Other platforms (Android, iOS, desktop) retain their existing download
capabilities. Tizen uses platform-aware streaming-first behavior.

## Supported streaming capabilities

| Capability | Status on Tizen TV | Notes |
|------------|-------------------|-------|
| HTTPS streaming | Verified | Tizen native player supports HTTPS |
| Progressive audio streaming | Verified | Standard HTTP audio streaming |
| HTTP range requests | Verified | Supports seeking within streams |
| HLS streams | Verified | Tizen AVPlay supports HLS |
| Seekable playback | Verified | For seekable stream types |
| Stream metadata | Verified | ICY metadata parsing |
| Expiring signed URLs | Verified | URLs resolved before playback |
| Authentication headers | Verified | Passed to native player |
| Redirect handling | Verified | HTTP redirects followed |

Codecs not verified on Tizen TV: DASH, FLAC, ALAC, DSD.

## Native audio engine

Mornye uses the Tizen-native media playback API (AVPlay equivalent through
Flutter-Tizen's embedder). Required functionality:

- Play remote URL
- Pause / Resume / Stop
- Seek (where supported)
- Playback position and duration reporting
- Completion event
- Playback error event
- Track transition
- Player disposal
- Temporary buffering
- Resource cleanup

Volume uses the appropriate TV system volume mechanism — Flutter's
`setVolume` does not control physical TV volume.

## Authorization and security

- Stream URLs are resolved **when needed**, not hours before playback
- Expired URLs are not persisted as long-term playback sources
- Signed URLs containing credentials/tokens are **never logged**
- Extension-provided stream data is treated as untrusted:
  - URL scheme, host, MIME type, and redirect behavior are validated
  - Unexpected local-network destinations are blocked
- Download-only providers are kept separate from streaming-capable providers

## Retry and error handling

- Exponential backoff with a maximum retry limit
- No infinite retry loops
- Understandable user-facing messages for network errors
- Expired authorization and signed URLs handled gracefully
- Stream redirect and TLS error recovery

## Diagnostics

Internal diagnostic logs redact:

- Passwords
- Tokens
- Signed URL query parameters
- Authorization headers
- Personal credentials

Complete music URLs containing private credentials are never logged.
