# aGram: how the message list is built

Static analysis of two aGram builds, done to compare their conversation/message list with BetterTG's:

| Build | Bundle ID | Version | Code readable? |
|---|---|---|---|
| iOS (IPA from `~/Downloads/extracted/aGram 1.2.3.ipa`) | `com.appsuite.agramios` | 1.2.3 | **No.** FairPlay-encrypted (`cryptid 1`) |
| macOS (`/Applications/agram.app`) | `com.appsuite.agram` | 1.4.7 | **Yes.** Unencrypted, ObjC + Swift metadata intact |

The macOS build was decompiled (Hopper, arm64 slice). The iOS build could only be inspected from its
unencrypted parts (imports, class hierarchy, localized strings). Decryption was not attempted.

**How the two relate.** Both apps come from the same developer and codebase. The source paths embedded in
the Mac binary are `…/suite/agram/agram/App/Features/ConversationFeature.swift`, and both apps statically
link TDLib through TDLibKit. Their **UI layers differ**: the Mac app uses AppKit (`NSTableView`), while the
iOS app is SwiftUI hosting UIKit tables. The iOS app also has features the Mac app lacks: configurable
readout templates, seven rotors instead of three, and album rows. So the Mac code describes the shared
*pipeline* well, and the iOS *view layer* only by analogy.

Confidence labels: **Observed (decompiled)** means read in Mac pseudocode/disassembly. **Observed (metadata)**
means read from type metadata, imports or strings. **Inferred** means reasoned from observed facts.
**Unknown** means not determined.

---

## 1. TL;DR: the Mac pipeline, end to end

```
TDLib ─▶ MessageService (per-chat [Message] cache, Combine subjects, disk cache)
           ▲                                   │
           │ fetchHistory(chatId, from, limit) │ newMessage / messageUpdated subjects
 MessageServiceBackedStore (adapter: 3 attempts, 0/300/700 ms backoff)
           ▲                                   │
           │ Effect.fetchHistory / .fetchOlder │ Environment.liveMessages
 ConversationFeature  (TCA-style: State, Action, Effect, Environment; reducer is pure)
   State.messages  ── sorted by date ascending, deduped by id on every merge
           │  messagesPublisher.removeDuplicates().sink { [weak self] in self?.apply($0) }
           ▼
 ConversationViewController.apply(messages)
   1. remember the first visible .message row and its on-screen y (scroll anchor)
   2. rows = buildRows(messages, unreadAnchorId, topicResolver)   ← a flat [ConversationRow]
   3. tableView.reloadData(); layoutSubtreeIfNeeded()
   4. first load or was within 4 pt of bottom → scrollRowToVisible(last)
      else → find anchor message's new row and scroll so it keeps its old y
   5. maybeRequestMore()  (auto-page if near top or content doesn't fill the viewport)
           ▼
 NSTableView data source: numberOfRows = rows.count; viewFor(row) switches on the row case
```

There is **no diffable data source and no incremental insert/delete**. Every change to the `[Message]`
array rebuilds the whole row array and calls `reloadData()`. Visual stability comes entirely from the
anchor-and-restore step.

## 2. Data model (observed, metadata)

`ConversationViewController.ConversationRow`. Its enum tags are confirmed in the decompiled builder:

| Tag | Case | Payload |
|---|---|---|
| 0 | `dateHeader` | `Date` (start of day) |
| 1 | `topicHeader` | `(topicId: Int64, name: String, colorIndex: Int)` |
| 2 | `message` | `Message` |
| 3 | `unreadSeparator` | — |

`RotorAnchorKey` mirrors it with identity-only payloads: `message(id)`, `dateHeader(Date)`,
`topicHeader(id)`, `unreadSeparator`.

`ConversationFeature.State`: `chatId`, `topicId?`, `messages: [Message]`, `isLoading`, `isLoadingOlder`,
`hasMoreOlder`, `error?`, `draft`, `isSending`, `acknowledgedIds: Set<Int64>`, `unreadAnchorMessageId?`,
`replyingToMessageId?`, `editingMessageId?`.

`ConversationFeature.Action`: `loaded([Message])`, `loadFailed`, `loadedOlder([Message])`,
`loadOlderFailed`, `updateDraft`, `sent`, `sendFailed`, `receivedLive([Message])`, `markVisible(ids:)`,
`beginReply/beginEdit/deleteMessage/react/unreact/pinMessage/unpinMessage`, `load`, `loadOlder`, `send`,
`edited`, `cancelReply`, `cancelEdit`.

`ConversationFeature.Effect`: `fetchHistory(fromMessageId:)`, `fetchOlder(fromMessageId:)`, `sendMessage`,
`editMessage`, `viewMessages(ids:)`, `deleteMessages`, `addReaction`, `removeReaction`, `pin`, `unpin`,
`persistDraft`, `persistClearDraft`.

`Message` has these fields: `id, chatId, senderId, date, content: MessageContent, isOutgoing, isPinned,
canBeEdited, canBeDeletedOnlyForSelf, canBeDeletedForAllUsers, canBeForwarded, replyToMessageId?,
replyInfo?, forwardInfo?, interactionInfo?, sendingState?, editDate?, mediaAlbumId?, topicId?,
replyMarkup?, isRead, senderName`. `MessageContent` is an app-side enum with about 60 cases. TDLib types
are mapped into it; TDLibKit types are not used directly in the UI.

## 3. Building the rows: `buildRows` (`sub_1002cc5c0`), observed (decompiled)

Signature as recovered from the call site in `apply`:
`buildRows(messages, unreadAnchorId: Int64, anchorIsNil: Bool, topicResolver: ((Int64) -> TopicLabel?)?)`.

```swift
// Reconstruction of the decompiled control flow (names are mine).
func buildRows(_ messages: [Message], unreadAnchorId: Int64?,
               topicResolver: ((Int64) -> TopicLabel?)?) -> [ConversationRow] {
    var rows: [ConversationRow] = []
    rows.reserveCapacity(messages.count + max(1, messages.count / 10))
    var unreadInserted = false
    var previousDay: Date? = nil
    var lastTopicId: Int64? = nil
    var firstTopicCheck = true
    let calendar = Calendar.current

    for message in messages {                          // messages are already date-ascending
        // 1. Unread separator: once, before the first *incoming* message newer than the anchor.
        if !unreadInserted, let anchor = unreadAnchorId,
           message.id > anchor, !message.isOutgoing {
            rows.append(.unreadSeparator)
            unreadInserted = true
        }
        // 2. Day header whenever startOfDay(date) changes.
        let day = calendar.startOfDay(for: message.date)
        if day != previousDay {
            rows.append(.dateHeader(day))
            previousDay = day
        }
        // 3. Topic header (forums only: resolver is non-nil) when topicId changes.
        if let resolver = topicResolver, let topicId = message.topicId,
           firstTopicCheck || topicId != lastTopicId {
            if let label = resolver(topicId) {
                rows.append(.topicHeader(topicId: topicId, name: label.name, colorIndex: label.colorIndex))
            }
            firstTopicCheck = false
            lastTopicId = topicId
        }
        // 4. The message itself: one row per message (no album grouping on Mac).
        rows.append(.message(message))
    }
    return rows
}
```

Details worth noting:
- The order of insertion per message is **unread separator → date header → topic header → message**.
  So when the first unread message also starts a new day, the separator comes *before* that day's header.
- The unread condition skips outgoing messages, so your own replies after the anchor never get the separator.
- The capacity heuristic (+10%, minimum +1) reflects the expected number of header rows.
- Messages are sorted **by `date`** (stable sort, `Date.<`; observed in the specialized merge sort the
  reducer calls), not by id.

## 4. Applying updates: `apply(messages)` (`sub_1002c1d34`), observed (decompiled)

1. Logs `[conv-trace] apply chatId=… count=…`. Sets `isProgrammaticScroll = true`.
2. Computes whether the user is at the bottom: `contentView.bounds` vs table height with a **4 pt**
   tolerance.
3. Walks `rowsInRect(visibleRect)` from the top and takes the **first visible `.message` row** as the
   anchor. It stores the message id and that row's `rectOfRow` y.
4. Stores `self.messages`, rebuilds `rows = buildRows(...)` (anchor and topic resolver come from the
   feature state and VC), then calls `reloadData()` and `layoutSubtreeIfNeeded()`.
5. Scroll policy:
   - first population (rows were empty) → `scrollRowToVisible(rows.count - 1)`
   - was at bottom → `scrollRowToVisible(rows.count - 1)`
   - otherwise → find the anchor message's new row (`sub_1002c25a4`: linear scan of `rows` for
     `.message` with that id) and `contentView.scroll(to:)` so it sits at the same y as before, then
     `reflectScrolledClipView` (`sub_1002c27c4`). Prepending older pages therefore doesn't jump.
6. Calls `maybeRequestMore()`, then resets `isProgrammaticScroll` on the next main-queue turn
   (`DispatchQueue.main.async` with a weak self).

The subscription is set up in `viewDidLoad`: `messagesPublisher.removeDuplicates().sink(apply)`.
`Message` is `Equatable`, so edits, status changes and reactions that change the array all trigger a full
rebuild.

## 5. Pagination: observed (decompiled)

There are three triggers, and all of them send `ConversationFeature.Action.loadOlder` (enum tag 17):

| Trigger | Where | Condition |
|---|---|---|
| Scrolling | `scrollViewBoundsDidChange:` → `sub_1002b58d0` | `!isProgrammaticScroll && clipView.bounds.origin.y < 200` (table is flipped, so this means within 200 pt of the top) |
| After every apply | `maybeRequestMore` (`sub_1002c28a0`) | `hasMoreOlder && !isLoadingOlder && !messages.isEmpty && (originY < 200 \|\| documentHeight <= visibleHeight + 4)`, dispatched async on main |
| VoiceOver rotor | rotor search found nothing going backwards → `sub_1002c3d30` | same `hasMoreOlder && !isLoadingOlder && !messages.isEmpty` |

The `documentHeight <= visibleHeight + 4` clause auto-fills short chats: it keeps paging until the content
can scroll.

Reducer (`sub_10011513c`, a jump table over the action; cases disassembled):
- `load`: `isLoading = true`, `error = nil` → effect `fetchHistory`.
- `loaded(batch)`: `isLoading = false`; `messages = batch.sorted(by: date)`; `hasMoreOlder = !batch.isEmpty`.
- `loadOlder`: guard `hasMoreOlder && !isLoadingOlder && !messages.isEmpty`; `isLoadingOlder = true` →
  effect `fetchOlder(fromMessageId: messages.first.id)`.
- `loadedOlder(batch)`: `isLoadingOlder = false`; `existing = Set(messages.map(\.id))`;
  `messages = (batch.filter { !existing.contains($0.id) } + messages).sorted(by: date)`;
  `hasMoreOlder = !batch.isEmpty` (it uses the raw batch, so a page made only of duplicates still counts as "more").
- `receivedLive(batch)`: the same id-dedupe, append and re-sort. Messages already present are **ignored**
  here; updates to existing messages arrive through the `messagesPublisher` path instead.

History adapter (`MessageServiceBackedStore.fetchHistory`, `sub_10004f394` / `sub_10004f790`):
- Logs `[conv] adapter.fetchHistory chatId= from= limit= before=` where `before` is the number of messages
  currently cached in `MessageService` for that chat.
- Up to **3 attempts**, sleeping **0 / 300 / 700 ms** before each one (static table `[0, 300, 700]` in `__DATA`).
  After each attempt it compares the cached count with `before` and returns once the cache has grown.
- If there's still no growth after 3 attempts: when paging older (`from != 0`) it returns `[]` and logs
  `no progress after retries — returning [] (top reached)`, which makes `hasMoreOlder` false. On the
  initial load it returns whatever is cached (`no growth on initial load — returning cached count=`).
- This works around TDLib's `getChatHistory` returning fewer, or zero, messages while it fetches from
  the server. Topic and comment-thread stores (`TopicMessageBackedStore`, `CommentThreadMessageBackedStore`)
  have identical retry loops with their own log prefixes.

**Unknown:** the page `limit` value. The effect runner passes it through the `MessageStore` protocol,
and I didn't trace it to a constant.

## 6. Cells: observed (decompiled + metadata)

`tableView(_:viewFor:row:)` → `sub_1002d106c` switches on the row case and dequeues with
`makeView(withIdentifier:owner:)`, falling back to creating the view if none is available:

| Row | View | Notes |
|---|---|---|
| `.dateHeader` | `DateHeaderCellView` | |
| `.topicHeader` | `TopicHeaderCellView` | clickable (`rowClicked`, `accessibilityPerformPress`) |
| `.message` | `MessageRowCellView` | `bubble` + `NSStackView` of optional subviews (text, meta, photo, voice, document, video, sticker, link previews, animation, poll, translation, reactions, comments button, see-more button); leading/trailing constraints for in/out alignment |
| `.unreadSeparator` | `UnreadSeparatorCellView` | two lines and a label |

Each row is wrapped in a `SilentRowView` (an `NSTableRowView` subclass, from `rowViewForRow`). Cell
configuration is instrumented: it logs `[perf] configure msgId=… total=…ms preview=…ms media=…ms urls=…ms
links=…ms label=…ms actions=…ms voOn=…`. Message text is capped at **1000 characters**, with a "See more"
expand button (`expandedMessageIds` in the VC).

## 7. Accessibility (Mac): observed (decompiled)

- **Each row is one VoiceOver element.** `accessibilityChildren` on all four cell types returns an empty
  array, the cell sets `accessibilityElement = true`, and the label is built in code (`sub_1002dc9bc`) from
  sender ("You" / name / "Someone"), body, "in reply to … from …", and "Reactions: …", joined with ". ".
  The label is cached in `cachedAccessibilityLabel`.
- **Custom actions only when VoiceOver is on.** The configure step checks
  `NSWorkspace.isVoiceOverEnabled`; if it's off it sets `accessibilityCustomActions = []` and skips
  building them. `MessageRowActions` supplies reply, edit, copy, pin, delete, react, go to latest,
  go to first unread, toggle playback, read aloud, poll actions, view comments and expand text.
- **Scoped children.** `AccessibilityScopedTableView.accessibilityChildren` returns only the cell
  views that already exist for the visible rows **plus 4 rows above and below**
  (`view(atColumn:row:makeIfNecessary: false)`). `accessibilityVisibleChildren` returns exactly the
  visible rows. This keeps VoiceOver from enumerating the whole history.
- **Rotors** (`SeparatorRotorDelegate`, `MentionsRotorDelegate`, `PollsRotorDelegate`): each search
  1. resolves the rotor's current item to a row, by walking up from the target element to its cell and
     matching it against `view(atColumn:row:)`, or else falling back to `lastRotorAnchorKey`, which
     survives `reloadData`;
  2. scans `rows` forward or backward with a predicate (for separators, any row that isn't `.message`);
  3. on a hit, calls `scrollRowToVisible`, creates the cell (`makeIfNecessary: true`), returns
     `NSAccessibilityCustomRotorItemResult(targetElement: cell)` with `customLabel = cell.accessibilityLabel`,
     and stores the new `RotorAnchorKey`;
  4. on a miss going backwards, triggers `.loadOlder` (see §5).
- **Read reporting by dwell.** A repeating `Timer` (main run loop, common modes; created in
  `sub_1002af428`, invalidated in `dealloc`) evaluates the visible message rows. `dwellSeenAt: [id: Date]`
  records when each one first became visible, and messages visible long enough are sent as
  `.markVisible(ids:)` → `Effect.viewMessages`. **Unknown:** the dwell threshold and the timer interval
  (the interval is loaded from a constant I couldn't resolve cleanly).

## 8. iOS 1.2.3: what we can say without its code

Observed (metadata) on iOS. See the previous version of this report for the full import lists.
- The message list sits in UIKit list machinery inside SwiftUI: 6 `UITableViewController` subclasses,
  `UITableViewDiffableDataSource` + `NSDiffableDataSourceSnapshot` including `reconfigureItems`,
  `UITableViewAutomaticDimension`, and UIKit custom rotors. No SwiftUI scroll-position APIs are imported.
- The strings describe more than the Mac app has:
  - seven message rotors (dates, links, mentions, pinned, media, voice messages, unread) versus three on Mac;
  - the user-configurable readout template with inheritance (`settings.readout.*`), which the Mac app lacks;
  - album rows ("Album, %lld items");
  - "Loading older messages" announcements; scroll-to-bottom with an unread count.

Inferred:
- The **data side is very likely the same**: TDLib → MessageService → `*BackedStore` with retries →
  `ConversationFeature` → `[Message]` sorted by date. The `[conv]` log prefixes, feature names and TDLibKit
  are shared.
- The **row model is likely the same idea extended**: date header, topic header, unread separator, message,
  plus an album case. But iOS uses a diffable data source, so it applies snapshots with stable item IDs
  rather than calling `reloadData`. In this build, `reconfigureItems` handles in-place edits.

Unknown without decryption: the iOS row enum, the snapshot identity type, whether the table is inverted,
and how album grouping is done.

## 9. Comparison with BetterTG and ideas

| Aspect | aGram (Mac, decompiled) | aGram (iOS, inferred) | BetterTG |
|---|---|---|---|
| History container | `NSTableView`, classic data source | `UITableViewController` + diffable | `ChatHistoryTableViewController` |
| Row model | flat `[ConversationRow]` enum rebuilt on every change | snapshot items | — |
| Update strategy | full `reloadData` + anchor/offset restore | `apply` + `reconfigureItems` | — |
| Ordering | `Message.date` ascending, stable sort; dedupe by id | likely same | — |
| Paging trigger | scroll < 200 pt, content shorter than viewport, rotor hits top | likely similar | `docs/chat-opening.md` gates pagination on `ready` |
| TDLib short pages | 3 attempts, 0/300/700 ms backoff, then "top reached" | likely same | — |
| Unread separator | before first *incoming* message with id > anchor | similar | unread header cell |
| Accessibility tree | one element per row; scoped children ±4 rows; actions only with VoiceOver on | richer rotors + readout templates | native cell owns the element |

Ideas worth evaluating, as design choices rather than copies:
1. **The retry/backoff wrapper around `getChatHistory`**, so a short page isn't mistaken for the top of
   the history: retry with small delays, and only then conclude `hasMoreOlder = false`.
2. **The "content doesn't fill the viewport" paging condition**, so short chats auto-load until scrollable.
3. **Rotor-driven paging**: when a backward rotor search finds nothing, load older messages. VoiceOver
   users can then reach older history without scrolling.
4. **A stable rotor anchor key** (`message(id)` / `dateHeader(day)` / …) that survives table reloads.
5. **Building accessibility custom actions only while VoiceOver is running** (a measurable configure-time
   saving according to their perf logs).
6. Scoping the table's accessibility children to the visible rows ±N. This matters for AppKit; whether UIKit
   needs it should be checked on device.

## 10. Evidence index

Mac binary: `/Applications/agram.app/Contents/MacOS/agram`, SHA-256
`8acace0229b24989c5d77b57016d46515b78ec39fa4e3451ae402d54dd5be73c`, arm64 slice analyzed. REA/Hopper
evidence for `viewForTableColumn:row:` → `sub_1002d106c`: `ev_b90c932548bc1d1f0bec674f09f9a0c909476fbd3f02a561b1db9e5e987193d3`.
Key procedures (arm64 addresses):

| Address | Role |
|---|---|
| `0x1002cc5c0` | `buildRows` |
| `0x1002c1d34` | `apply(messages)` |
| `0x1002c25a4` / `0x1002c27c4` | anchor row lookup / scroll offset restore |
| `0x1002c28a0` | `maybeRequestMore` |
| `0x1002b58d0` | scroll-near-top handler |
| `0x1002c3d30` | rotor reached top → `.loadOlder` |
| `0x1002d0e94` / `0x1002d0c50` / `0x1002c3f04` | rotor search / result / current-item resolution |
| `0x1002c3078` | separator rotor predicate scan |
| `0x1002c6e98` / `0x1002c7088` | scoped `accessibilityChildren` / `accessibilityVisibleChildren` |
| `0x1002d106c` | cell provider |
| `0x1002d94c0` / `0x1002dc9bc` / `0x1002dd7bc` | message cell configure / label / custom actions |
| `0x1002af428` | dwell timer setup |
| `0x10010edc4` / `0x10011513c` | `ConversationFeature.send` / reducer (jump table at `0x10011631c`) |
| `0x10004f394` / `0x10004f790` | history adapter + retry continuation (delays at `0x10365f0c0`) |

iOS binary: SHA-256 `f9d2f3dc7347cad553e0502f7f35bf5680b0f782a5a3772400a997f89e9adb05`; REA `inspect_macho`
`ev_1ad2295eafb820c0418a981f315e1cd5bd27cc648ed2a0f63fba4d0371e6b93f`.

The pseudocode in §3 is my reconstruction of the control flow, written to document behavior. It is not
aGram's source.
