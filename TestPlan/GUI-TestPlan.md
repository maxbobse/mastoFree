# MastoFree GUI test plan

_Generated from `test-plan.json` by `testplan.py render`. Edit the JSON, not this file._

**Device:** iPhone 17 simulator (iOS 27.3)  
**Account:** maxbob_dev (dev account, already signed in)

## Rules

- Use only the dev account. Never sign out, block, report, or clear all notifications.
- Any data a test creates (post, favourite, boost, bookmark, follow, theme) must be reverted by the end of that test.
- Record the result of every case immediately after running it with: python3 -I TestPlan/testplan.py set <run> <ID> <PASS|FAIL|BLOCKED|SKIPPED> "notes"

## Home

### HOME-01 — Timeline loads

Steps:
1. Launch the app signed in.
2. Open the Home tab.

Expected: Posts appear with avatar, display name, handle, relative time, visibility icon, content and action bar. No error state.

### HOME-02 — Pagination

Steps:
1. Scroll to the bottom of the Home timeline several times.

Expected: More posts load without duplicates; a spinner shows while loading.

### HOME-03 — Pull to refresh

Steps:
1. Scroll to top and pull down.

Expected: Refresh spinner shows and the list reloads without losing the list.

### HOME-04 — Toolbar menu destinations

Steps:
1. Open the top-left menu.
2. Open Lists, Direct Messages, Bookmarks and Favourites in turn, going back each time.

Expected: Each destination opens with a title and a list or sensible empty state, and Back returns to Home.

### HOME-05 — Media sizing

Steps:
1. Find a post with one image and, if available, one with several images.

Expected: Images fit the row width with rounded corners, keep sensible proportions, and never overflow or overlap other rows.

### HOME-06 — Link card and poll rendering

Steps:
1. Find a post with a link preview card and, if available, a poll.

Expected: Card shows image, provider, title; poll shows options or results. Nothing clipped.


## Post actions

### POST-01 — Favourite toggle

Steps:
1. Tap the star on a post.
2. Tap it again.

Expected: Star fills immediately and the count updates; second tap reverts.

### POST-02 — Boost toggle

Steps:
1. Tap the boost icon on a public post.
2. Tap it again.

Expected: Icon highlights and count updates; second tap reverts.

### POST-03 — Bookmark toggle

Steps:
1. Tap the bookmark icon.
2. Open Bookmarks from the Home menu to confirm.
3. Remove the bookmark.

Expected: Icon fills immediately, post appears in Bookmarks, and removal reverts it.

### POST-04 — More menu

Steps:
1. Tap the ellipsis on someone else's post and on your own post.

Expected: Others' posts: Share, Copy Link, Open in Browser, Mute conversation, Mute/Block/Report. Own posts: Edit, Pin, Delete instead.

### POST-05 — Post detail

Steps:
1. Tap a post body.
2. Check boosts and favourites links.
3. Go back.

Expected: Detail shows the post larger with full date, replies below (and ancestors above), counts link to account lists.

### POST-06 — Mention and hashtag links

Steps:
1. Tap a #hashtag in a post.
2. Tap an @mention if one is visible.

Expected: Hashtag opens its timeline in-app; mention opens that profile in-app.


## Other profiles

### PROF-01 — Open a profile

Steps:
1. Tap another user's avatar.

Expected: Header image, avatar, name, handle, bio, fields, counts and a Follow/Following button render correctly.

### PROF-02 — Posts / Replies / Media tabs

Steps:
1. Switch between Posts, Replies and Media several times, including quickly.

Expected: The list below changes every time to match the selected tab (Media shows only posts with media).

### PROF-03 — Followers and following

Steps:
1. Tap the Followers count, go back, tap the Following count.

Expected: Account lists load and rows are tappable to open profiles.

### PROF-04 — Profile menu

Steps:
1. Open the ellipsis menu on another user's profile.

Expected: Share, Open in Browser, Mute, Block, Report (and notification options if following) are listed. Do not choose destructive items.


## Compose

### COMP-01 — Open and cancel

Steps:
1. Tap the compose button.
2. Tap Cancel.

Expected: Sheet opens with keyboard focus; Cancel dismisses it.

### COMP-02 — Hashtag suggestions

Steps:
1. Open compose and type 'Hello #te'.
2. Observe the bottom of the sheet.
3. Tap a suggestion.

Expected: Chips with tag names and recent post counts appear above the toolbar; tapping one replaces '#te' with the full tag and a trailing space.

### COMP-03 — Option controls

Steps:
1. Toggle CW, open the visibility menu, toggle the poll editor.

Expected: CW field appears; visibility menu lists four options; poll editor shows choices, duration and multiple-choice toggle.

### COMP-04 — Character counter and Post button state

Steps:
1. Clear the text, then type some text.

Expected: Post is disabled when empty and enabled with text; counter decreases as you type.

### COMP-05 — Publish and delete a post

Steps:
1. Post the text 'GUI test post #test'.
2. Confirm it appears at the top of Home.
3. Delete it from its ellipsis menu.

Expected: Post publishes, Home refreshes to show it, and Delete (with confirmation) removes it.

### COMP-06 — Reply sheet

Steps:
1. Tap the reply icon on a post, then cancel.

Expected: Sheet is titled Reply, shows the replied-to banner and prefilled @mention.


## Explore

### EXPL-01 — Local / Federated / Trending

Steps:
1. Open Explore and switch between the three segments.

Expected: Each segment loads its own list; the list changes when the segment changes.


## Notifications

### NOTI-01 — All and Mentions filters

Steps:
1. Open Notifications and switch between All and Mentions.

Expected: Lists change per filter; empty state shown if none.

### NOTI-02 — Row rendering

Steps:
1. Inspect several notification rows and tap one.

Expected: Icon, avatar, 'name action' text, snippet and time are laid out cleanly; tapping opens the post or profile.


## Search

### SRCH-01 — Discover view

Steps:
1. Open Search with an empty query.

Expected: Trending hashtags and suggested people (if the server has them) are shown.

### SRCH-02 — Query results

Steps:
1. Search for 'mastodon'.

Expected: People, Hashtags and Posts sections appear after a short delay.

### SRCH-03 — Scopes

Steps:
1. Switch the scope between All, People, Posts and Hashtags.

Expected: Only the matching result type is shown for each scope.

### SRCH-04 — Hashtag timeline

Steps:
1. Tap a hashtag result.

Expected: Hashtag timeline opens with a Follow/Unfollow button in the toolbar.


## My profile

### ME-01 — Own profile

Steps:
1. Open the Profile tab.

Expected: Header, avatar, bio, counts, Edit Profile button and the Posts/Replies/Media tabs render.

### ME-02 — Menu destinations

Steps:
1. Open the ellipsis menu and open each entry: Bookmarks, Favourites, Lists, Direct Messages, Follow Requests, Suggested People, Muted Accounts, Blocked Accounts, Appearance, Settings.

Expected: Every entry opens without error and Back returns to the profile.

### ME-03 — Follow feedback in Suggested People

Steps:
1. Open Suggested People.
2. Tap Follow on one person.
3. Tap the button again to revert.

Expected: A spinner shows while the request runs, then the button reads Following; tapping again returns it to Follow.

### ME-04 — Edit profile form

Steps:
1. Tap Edit Profile.
2. Inspect the form.
3. Cancel.

Expected: Form shows current name, bio, fields, toggles and image pickers; Cancel closes without saving.

### ME-05 — Appearance presets

Steps:
1. Open Appearance.
2. Select Ocean, Sunset, Midnight, then Default.

Expected: Colors, fonts and avatar shape restyle the whole app each time; Default restores the original look.

### ME-06 — Settings

Steps:
1. Open Settings.

Expected: Account list with the current account checked, Add Account, Appearance link, server info and About are shown. Do not sign out.


## Layout

### LAY-01 — Landscape

Steps:
1. Rotate to landscape on Home, then rotate back.

Expected: Layout adapts without clipped or overlapping content.

### LAY-02 — iPad layout (optional)

Steps:
1. Run on an iPad simulator and open Home.

Expected: Tab bar becomes a sidebar or top bar and content stays readable. Mark SKIPPED if not run.


## System

### SYS-01 — No crashes or runtime errors

Steps:
1. Review the app logs captured during the run.

Expected: No crashes, no repeated runtime warnings or failed requests other than expected ones.

