# General creator text posts

This feature is distinct from course lesson publishing (`content_items`) and course-scoped discussions (`social_community_posts`). It supports short original text posts with public or campus-only visibility. Image/video attachments, assignment-service semantics and hashtag discovery are explicitly out of scope until their respective security contracts exist.

## Client operations

All operations use the existing authenticated `POST /api/social/{operation}` route. The server verifies the current session and student/admin role, then calls an allowlisted Supabase RPC with the user's bearer token. Caller-supplied author, institution, reviewer or report-owner IDs are never accepted.

| Operation | Request | Response | Authorization |
| --- | --- | --- | --- |
| `creatorPost` | `{ text, visibility, creationKey }` | `{ id, replayed }` | Current verified student with a public creator profile |
| `creatorPosts` | `{ limit?, beforeCreatedAt?, beforeId? }` | Array of `{ id, authorId, handle, displayName, body, visibility, created_at }` | Current verified student; only visible rows returned |
| `creatorPostsByCreator` | `{ creatorId, beforeCreatedAt?, beforeId?, limit? }` | Stable page of text posts with engagement state | Current verified student; author visibility, campus, blocks and creator restrictions apply |
| `creatorPostLike` / `creatorPostUnlike` | `{ postId }` | `{ liked, likesCount, replayed }` | Current verified student; post must remain visible under current campus, block and creator restrictions |
| `creatorPostComments` | `{ postId, beforeCreatedAt?, beforeId?, limit? }` | Array of visible comment IDs, aliases, bodies and timestamps | Current verified student; post and comments must remain visible |
| `creatorPostComment` | `{ postId, text, creationKey }` | `{ id, replayed }` | Current verified student; honors creator comment restrictions |
| `removeCreatorPostComment` / `reportCreatorPostComment` | `{ postId, commentId }` / `{ postId, commentId, reason }` | `{ removed, replayed }` / `{ id }` | Author or post creator may remove; a viewer may report only a visible comment they did not author |
| `creatorPostCommentReportQueue` / `reviewCreatorPostCommentReport` | `{ limit? }` / `{ id, decision, reason }` | Open reports / `{ id, commentId, status }` | Current active platform admin only; review is audited |
| `reportCreatorPost` | `{ postId, reason }` | `{ id }` | Current verified student; cannot report own or invisible post |
| `creatorPostReportQueue` | `{ limit? }` | Array of open reports and post text | Current active platform admin only |
| `reviewCreatorPostReport` | `{ id, decision, reason }` where decision is `hide` or `dismiss` | `{ id, postId, status }` | Current active platform admin only; action is audited |

Creation keys are sender-scoped idempotency keys. Repeating a matching create returns the original ID; reusing the key with different content conflicts. The feed uses a descending `(created_at, id)` cursor and caps each page at 50 rows. Use the last row's timestamp and ID for the next request.

Pagination timestamps retain PostgreSQL microsecond precision and their explicit timezone; clients and adapters must not normalize them to JavaScript millisecond timestamps before requesting the next page. Cursor timestamp and ID must be supplied together.

## Discovery and compatibility

Existing authenticated `POST /api/social/feed`, `/search` and `/creators` keep their request/response shapes. When the server-owned `STUDENT_CREATORS_CREATOR_POSTS_ENABLED` flag is true, the adapter selects `public.social_discover_with_posts`; otherwise it uses the original `public.social_discover`. Both are authenticated, current-session, visibility-aware reads. The legacy RPC excludes text before applying its result limit, so disabling posts cannot crowd eligible videos out of the result. Learning/watch recommendations continue to use the legacy lesson contract rather than treating text IDs as playable media. The independent public UI flag controls whether the browser renders text cards and publishing controls.

The proposed production artifact includes the new discovery RPC, the text-only creator follow/contact integration and all required function/grant changes. Disposable tests must not supply a different discovery implementation that masks an incomplete production migration. Text-only creators can receive an initial message only with their messaging preference enabled and all current eligibility/restriction/block checks satisfied.

Comment visibility and visible counts exclude either-direction blocks involving the commenter as well as the post author. Dismissing one comment report leaves independent reports open; hiding can resolve the other reports. Actor-wide quota locks serialize comments/reports across posts and likes across content IDs. Browser state is scoped to the signed-in actor; changing accounts clears drafts, feeds and moderation state rather than rendering a previous account's data while a new request is pending.

Campus posts are visible only to verified students from the author's institution. Public posts are visible to any verified student. Both modes honor current-session validity, creator view restrictions, either-direction blocks, author verification and the existence of a public creator profile. Hidden posts disappear from future feed requests. Report dismissal does not hide content; moderation hide resolves open reports for that post and writes an audit event.

Reactions use `social_creator_post_likes` behind `social_creator_post_like_action`; authenticated clients cannot read or mutate the table directly. Each toggle verifies the post is currently visible, serializes same-viewer retries, rate-limits new likes, and returns the confirmed liked state and aggregate count. Comments use a separate table and paged RPC, with author/post-owner removal and a private staff report queue. Hiding a comment resolves its open reports; dismissing a report does not hide the comment. Discovery and creator profiles return `likesCount`, `likedByMe` and `commentsCount` for text posts only. A public creator alias becomes publicly discoverable when backed by an eligible public text post, but text-post bodies remain available only through verified-student authenticated RPCs; campus-only posts never make a profile public by themselves.

## Activation and verification

`hosted-creator-posts.sql`, `hosted-creator-post-engagement.sql`, `hosted-creator-post-comments.sql` and `hosted-creator-post-pages.sql` remain disposable CI contracts. Their proposed production counterpart is `db/production/0023_creator_text_posts.sql`, sequenced after invited identity `0021` and owner status `0022`, and exercised in CI against a disposable PostgreSQL database. The connected project `jnkqmlbkkvccnxrgkpno` was previously read-only inspected at migration head `20261127013650`. Installed definitions, grants and migration hashes must still be reconciled before approving installation; the earlier inspection is not schema-compatibility acceptance. This migration has **not** been applied to the hosted project, and no production database was changed. The feature must remain unavailable in hosted production until the migration has passed final CI/review and a separately approved installation. The interface requires `NEXT_PUBLIC_STUDENT_CREATORS_CREATOR_POSTS_ENABLED=true`, and the API independently requires `STUDENT_CREATORS_CREATOR_POSTS_ENABLED=true`; both must stay unset/false until installation and hosted verification.

The post creator requires a previously configured public creator profile. The post page gives that requirement to the user; profile-onboarding parity remains a separate product task. Moderation review is available in the hosted admin moderation screen. No automatic account punishment is performed by reports.
