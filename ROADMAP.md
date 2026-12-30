# MastoFree roadmap

Ideas and planned work, roughly in priority order. Move items to "Done" as they ship.

## Planned

### Background notifications
- **Push via Web Push:** register a push subscription with the server (`POST /api/v1/push/subscription`) so notifications arrive when the app is closed. Mastodon delivers Web Push to a URL, not to APNs directly, so this needs a small relay service that decrypts the payload and forwards it to APNs.
- **Fallback without a relay:** poll notifications in the background with `BGAppRefreshTask` and post local notifications for anything new. This is less timely, but needs no server.
- Per-account settings for which notification types to show (mentions, boosts, favourites, follows, polls).
- Badge count for unread notifications, and a notification service extension that shows the sender's avatar.

### Timelines and reading
- Live updates through the streaming API (WebSocket / SSE) instead of pull to refresh.
- Remember the scroll position in Home and load newer posts with a "N new posts" indicator.
- Server-side filters (keywords) applied to timelines.
- Translate a post (`POST /api/v1/statuses/:id/translate`) where the server supports it.
- Follow-up fix: reading position markers (`/api/v1/markers`) so Home syncs with other clients.

### Posting
- Scheduled posts.
- Mention autocomplete while typing `@`.
- Edit existing polls and media descriptions from the compose screen.
- Drafts that survive closing the compose sheet.
- Quote posts (where the server supports them).

### Accounts and settings
- Domain blocks and per-account "hide boosts" management screen.
- Preferences: default visibility and language, and the media sensitivity default, stored on the server.
- Announcements from the server.
- Report flow with category and rule selection.

### Polish
- Accessibility pass: Dynamic Type, VoiceOver labels, contrast.
- iPad: multi-column layout (sidebar + timeline + detail) and keyboard shortcuts.
- Localization.
- App icon, launch screen and an onboarding screen explaining servers.

## Done
- Sign-in (OAuth), multiple accounts, Keychain token storage.
- Home, local, federated and trending timelines; hashtag, list, bookmark and favourite timelines.
- Posting with media, alt text, polls, content warnings, visibility, replies and edits, plus hashtag suggestions.
- Profiles (view and edit), follow, mute and block, followers and following.
- Notifications, search, direct messages, lists and follow requests.
- Themes and appearance settings.
- GUI test plan with run-to-run comparison (`TestPlan/`).
