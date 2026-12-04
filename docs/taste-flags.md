# Taste flags: "not interested" and "don't count this"

> **Since 2026-10-30** Aoide runs on [Melete](https://github.com/Virel0/Melete),
> which serves the sidecar's `/aoide/*` routes at the same paths, signed in with
> Melete's tokens. Track ids are Melete's, and the server the brief was
> written for is called the previous server; the brief is otherwise kept as
> written.

*Proposed 2026-09-04 from the client side. Agreed the same day: the sidecar accepts `track_flags` as of 1.9.0.0 and advertises `acceptedEntities` in `/aoide/sync/status`. Both clients hold `track_flags` ops locally — neither pushed nor quarantined — until that list names the entity, so either deployment order is safe.*

## Why

Every smart playlist, mix and station Aoide offers is computed from the play
history the clients keep. That history is only as good as its worst week: one
holiday of a child's playlist, or a sleep playlist that runs all night, skews
"Heavy Rotation", "Rediscover Mix" and every rule that reads `play_count` or
`last_played`, until it can be excluded. The brief we are following puts it
plainly: recommendations must be correctable.

Two flags, per track, synced like a like:

| flag | meaning | effect |
|---|---|---|
| `notInterested` | never offer this to me | excluded from mixes, stations, smart-playlist *results* and shuffle weighting; still playable and still in ordinary playlists |
| `dontCount` | a play of this is not a fact about my taste | new play events for it are not recorded at all; existing history is untouched — including plays another device recorded before it saw the flag, which is why evaluation reads the flag rather than trusting the events never to have existed |

## Wire form

A new entity, **`track_flags`**, not fields on `likes`: a like and a flag set
from two devices at once must both survive, and `likes` merges whole-row. This
one merges **per field** with `fieldUpdatedAt`, exactly like `playlists`.

```json
{
  "id": "…",                       // one row per track per user; uuid minted by the first writer
  "trackId": "…",
  "contentKey": "…",               // so a relink after a rescan finds it, like everything else
  "notInterested": false,
  "dontCount": false,
  "updatedAt": 1757000000000,
  "originDevice": "…",
  "fieldUpdatedAt": { "notInterested": 1757000000000, "dontCount": 1756000000000 },
  "deleted": false
}
```

Ops travel through `POST /aoide/sync/push` / `GET /aoide/sync/pull` as today,
with `entity: "track_flags"`. Deduplication is by `(user, trackId)` on
`applyRemote`, the same way `likes` dedupe on their unique index.

## Questions for the server side

1. Does the sidecar pass an op with an entity name it has not seen through the
   log untouched, or does it reject it? If it rejects, `track_flags` needs
   adding server-side before the clients can push one.
2. Export: nothing. The previous server has no concept of these; they never reach it.
3. Retention: same as `likes` (kept).

## Client work, once agreed

- CurationKit / curation-store: table `track_flags`, `SyncEntity.trackFlags`,
  per-field merge, `record()` path, and dedupe on apply.
- Recording: `beginPlay` returns early for a `dontCount` track.
- Evaluation: `SmartPlaylist.evaluate`, `Mix.narrow`, instant-mix/station seeds
  and `playWeights` all drop `notInterested`.
- UI: two toggles in every track context menu on both apps, and a "Hidden from
  mixes" list under Settings so a flag can be found and undone.
