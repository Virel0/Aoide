# Arrangement: what a mix still cannot see

> **Since 2026-10-30** Aoide runs on [Melete](https://github.com/Virel0/Melete),
> which serves the sidecar's `/aoide/*` routes at the same paths, signed in with
> Melete's tokens. Track ids are Melete's, and the server the brief was
> written for is called the previous server; the brief is otherwise kept as
> written.

*Asked of the sidecar on 2026-09-10 and **shipped in 1.15.0.0** the next day; the built contract is in the sidecar's own `client-integration.md`. Asked because a beat-matched,
key-aware, bass-swapping transition still did not sound like a DJ had made it,
and the reason is not in the grid.*

## Where we are

The [beat grid](beat-grid.md) gave us the two things a transition is built on,
and they work: two records land on the same beat and stay there, and the low end
belongs to one of them at a time. Measured on the decks, two records a beat
apart come out within two milliseconds of each other across a fifteen-second
mix, and the level holds within a decibel of one record playing.

That is the *physics* of a mix. What is missing is everything about the
**music**.

## The four things a transition has to get right

A DJ's own account of it, and where we stand:

| | | |
| --- | --- | --- |
| **Tempo and phase** | Same tempo, kicks on the same beat | **Done.** Bend of at most 6%, pitch preserved, sample-accurate start on a downbeat, both decks on one clock |
| **Phrase** | Mix on 8/16/32-bar boundaries: intro into outro, build into build | **Half.** The mix is a whole number of bars and both ends land on downbeats — but nothing here knows where a *phrase* starts, let alone an intro or a drop |
| **Key** | Same, adjacent, or relative on the Camelot wheel | **Half.** Keys are read; a clash shortens the mix. Nothing filters or ducks to hide one |
| **Energy** | Similar density and weight; gain-matched first | **Gain only.** Both records are levelled to −18 LUFS. Nothing knows a breakdown from a peak |

The gap that matters most is the second one, and it has a name: *dropping a new
chorus on someone else's chorus is the most common amateur mistake.* Nothing in
this system can currently avoid making it, because nothing knows which part of
either record is playing.

## What is wanted

Per track, from the decode that already happens:

### 1. Sections

```
sections: [
  { "startMs": 0,      "endMs": 30040,  "kind": "intro",      "energy": 0.21 },
  { "startMs": 30040,  "endMs": 60080,  "kind": "build",      "energy": 0.55 },
  { "startMs": 60080,  "endMs": 120160, "kind": "drop",       "energy": 0.94 },
  { "startMs": 120160, "endMs": 150200, "kind": "breakdown",  "energy": 0.38 },
  …
]
```

Boundaries on downbeats of the existing grid, and ideally on phrase boundaries.
`kind` from a small closed set — `intro`, `build`, `drop`, `breakdown`,
`outro`, `verse`, `chorus`, `unknown` — with `unknown` an honest and expected
answer. `energy` normalised within the track, so a quiet record's drop still
reads as its loudest part.

**What the clients would do with it:** bring a record in during something thin
and take one out during something that is ending. Never start a drop under
another drop. Prefer a mix whose two sides agree in energy, which is the fourth
requirement above and is unreachable without this.

### 2. The phrase grid

```
phraseBars: 8            // or 16, or null when the structure will not commit
phraseAnchorMs: 19994.5  // the downbeat that begins a phrase
```

Bars are known already; phrases are not, and they are what a mix is counted in.

### 3. Vocals

```
vocals: [ { "startMs": 45000, "endMs": 88000 }, … ]
```

Two lead vocals over each other is the other thing on every DJ's list of what
not to do, and it is not something a client can hear. Rough is fine: a client
would use it to refuse an overlap where both records are singing, and to prefer
an outgoing instrumental passage.

## What this is not

Not stems, not a neural model of taste, not a recommendation of what to play
next. Section boundaries and a vocal flag are measurements of a file, in the
same family as loudness, silence bounds and the beat grid, and they come from
the same decode.

## What the clients will do if it never arrives

What they do now: refuse more often. Without knowing structure, a long mix is a
gamble on the two records being in compatible parts of themselves, and the safe
response to a gamble is a shorter overlap. Every improvement here is an
improvement in how *often* a mix can be attempted, not in whether one is
possible at all.


## As built (sidecar 1.15.0.0), and what the client does with it

All three parts. Two things the rig caught on the way, both of which changed
tempi the clients already held: a short loud passage had been deciding whole
tracks' tempi (one file read 73 BPM with its sung bridge and 128 without), and a
beat-free breakdown had been inventing tempo changes. The server dropped every
tempo and grid it had measured so the levelled estimator could take them again;
iOS drops its own caches of both for the same reason.

Decisions relayed and honoured:

- `verse` and `chorus` are never returned; `unknown` is common and real.
- `vocals` has three states. **`null` is treated as singing throughout.**
- A build must sit between something quieter and something louder, or every
  breakdown before a drop would have been one.

The planner (`DJTransition.swift`) now does three things it could not:

1. **Starts a mix on a phrase line**, not merely a bar line, on both records —
   the outgoing start goes back to the phrase it sits in, and the incoming entry
   does the same from its mix-in point.
2. **Refuses a mix where both records may be singing** during the overlap. An
   unknown counts as singing: a false positive costs a mix, a false negative is
   two voices over each other.
3. **Gives a drop-onto-a-drop eight bars rather than sixteen.** Nothing here can
   yet find a better place to come in; it can decline to sit there for long.

Energy is not used yet. It is the ingredient for choosing *where* to come in —
a build rather than a drop — which is the next thing.


## Scoring, and the crossover

Two more from the sidecar's reading of how others have done this, both taken.

**A weighted score sets the length.** Refusing on one criterion at a time meant
a key clash was eight bars and a tempo gap was no, and nothing in between could
be said. `MixScore` grades five things — tempo (free to two per cent, gone at
six), key, singing, energy at the exit and entry, and what kind of section each
is — and the total earns thirty-two, sixteen or eight bars, or a crossfade. A
pair with nothing *known* against it gets sixteen; half a minute together has to
be earned by knowing the records suit each other. Two hard rules stay outside
the score, because a score can be outvoted and some mistakes should not be: two
records singing is refused, and a drop onto a drop is capped at eight.

The score also chooses **where the incoming record comes in**: its mix-in point,
or the start of any build, intro or breakdown it has, whichever scores best —
coming in on the build is what a DJ does, and the mix-in point is only where the
groove starts.

**The bass swap is a high-pass now, not a shelf.** A shelf turns the low end
down; a kick's harmonics and a bass line's upper notes still come through it,
and two of those under each other is exactly the mud the swap exists to stop. A
second-order high-pass takes the low end out, and its corner is swept across the
swap on a log scale from 20 Hz to 220 Hz — halfway is 66 Hz, not 120, because
that is how frequency is heard. Rendered and measured: the level through a mix
still holds within a decibel, and 60 Hz is 22 dB down on the record that has
given its bass up.

**Not taken:** ramping the bend in over the first bars. The incoming record is
bent before it is audible and eased back over eight seconds after the mix, so
there is no moment at which a listener could hear the bend arrive.


## Homewrecker into Birds of a Feather

Two pop records, ~100 into ~105, 3B into 10B, a voice on each. A listener
reported the result as "mashing the beats and vocals together", and a DJ's
account of how the pair *should* be handled — a short, EQ-managed hand-off,
never a long harmonic blend — found exactly where this was wrong.

**It had mixed them on tempo and key alone.** The arrangements had not been
fetched (the server had just dropped its rows to re-measure), and without them
the score treated "nothing known" as neutral: eight bars, two singers, two keys.
So: **a record that has not been read is not mixed.** Matching tempo is not a
substitute for knowing the arrangement, and a record the server has not got to
yet crossfades, which is fine.

**A known key clash is capped at eight bars**, whatever the score says.

**Something to hide gets the filter fade.** When the keys are known to clash or
either record is singing across the overlap, the outgoing record's high-pass
corner sweeps up to 1.5 kHz across the first half of the mix — bass, chords and
the body of a voice go; hats, snare and air stay — so by the time the incoming
record has its bass, the old one is rhythm. Its melody and the new one's are
never on top of each other, which is the whole point. Rendered and measured:
the pair thins by design and never drops more than six decibels below one record
alone. Pairs with nothing to hide keep the blend; a filter on every hand-over is
how a robot announces itself.

**The incoming record comes up over half the mix**, not within a bar. A DJ
raises the new record's drums and top under the old one over eight to sixteen
bars; the bass still arrives at the swap, so this only governs how the hats and
the air get there.


## Programming the set

Auto DJ now decides *when* as well as *how*. `SetProgrammer` aims to play about
sixty per cent of a record — never less than a minute and a half, never more
than five minutes — and leaves at the closest section boundary to that target
at which a loud part *ends*: a drop into a breakdown or an outro, on a phrase
line, no earlier than forty per cent in and no later than the record's own
mix-out point. A record with no drop plays out, which is what such a record
deserves.

The scrubber runs to the exit rather than to the file's end, because a bar
that stops at sixty per cent is a bar lying. And Infinity is on whenever Auto DJ
is: a set that ends is not a set.


## Cuts and echo-outs

A pair that has been read but cannot be mixed — tempi too far apart to bend, or
both records singing — used to crossfade, which for two singers is the vocal
clash by another route. It is **cut** now, the way a DJ would: the outgoing
record stops on the phrase line at its exit and the incoming one starts on the
phrase line at its entry, that instant, at its own tempo.

Out of something loud into something quieter it is an **echo-out**, and an
echo-out is a bridge, not a backdrop. The outgoing record stops on its phrase
line and its last hit repeats — a delay of one beat of *its* tempo, 65%
feedback, 3.7 dB down a repeat — across **one bar of nothing else**; the new
record lands on the next downbeat, a bar after the cut, while the fourth
repeat is still fading under it; the tail runs two bars in all. The fader
stays open for the first 60% of the tail so the repeats decay on the feedback
alone and closes over the rest so the ring ends rather than stopping dead.
And the low end is swept out of the tail across the gap — the deck's
high-pass sits *after* the delay and is run from 20 Hz to 200 by the time the
new record's kick arrives — so there is not an old kick still ringing under
the new one.

All of it rendered and measured: after a cut the clicks arrive at the new
record's tempo and none at the old one's; after an echo-out the repeats fall
one beat of the old tempo apart, the third is within a few decibels of the
feedback's own decay, one is still sounding where the new record's first beat
lands exactly a bar after the cut, a 60 Hz thump's fourth repeat is under 15%
of its first, and the tail is silent once it is over.

Two versions came before this one. The first rang for two seconds at 45%
with the fader closing from the start: one audible repeat, then the new
record — a cut with a hiccup. The second rang for two bars at 60% but
started the new record *on* the cut, which buried the tail under it, and
what that sounded like was still a cut. The listener's own account of the
effect — *song → rhythmic ghost of the last hit → new song* — is what the
gap is for.

A pair that has not been read still crossfades. A cut is a decision about two
records, and a decision needs to know them.

## Where the exit actually falls

Two rules found by a listener hearing a record leave *right before its
chorus* into a slower song — twice, for two different reasons:

- **A cut looks for a line nobody is singing across, but only inside the
  part the exit was chosen in.** The cleanest rest anywhere near a chorus is
  the breath before it; a search that could reach it would leave the record
  on the brink of the hook. The search stays inside the section; a rest in
  the hook is taken, the breath before it is not.
- **A moment moves onto a phrase line only when one is within two bars** —
  the server's own rule for its section boundaries. An exit is the end of the
  hook on the bar the server put it on; snapping it to the phrase line *at
  or before* it moved it up to seven bars back, into the hook. The same for a
  mix's start, which is counted back from the exit; an entry may move either
  way, onto the nearest. Five rows of the planner's parity table moved with
  this and a forty-first pins the forward snap: the desktop and the sidecar
  carry the same rows.

The lyrics were also fixed in passing: on the decks they read the idle
player's clock and froze. And the scrubber runs the whole record now, with a
mark where the set will leave it, rather than ending at the exit.

## The exit is chosen for the pair

*Asked 2026-09-14: "the exit spot and the spot in the new song should be
dynamically chosen for the transition based on what sounds best."* Half of
that was already so — the entry has always been chosen per pair, from the
incoming record's mix-in point and the start of every build, intro and
breakdown, scored against where the outgoing record leaves. The exit was not:
the set programmer chose *one* hook end per record, on its own, and the
planner took it.

Now the programmer offers **every** hook end inside the window, best first
(closest to the 60% target), and the planner tries each against every entry.
The set's own first choice stands unless a mix from another exit scores at
least **0.1** better — a different exit means more or less of the record, and
that is only worth it when the join is clearly better, not marginally. When
the first choice cannot be mixed from at all (two voices, say), the best of
the rest is taken outright. The mark on the bar moves to where the plan
actually leaves once the hand-over is booked.

Pinned: candidates in order; a tie leaves the set's choice; a 0.14 gap moves
the exit; a gap under the margin does not; one exit given is the exit taken
(the parity tables are on that path and did not move); none given is the
record's own mix-out.

## The echo-out, third pass: a throw, not a mix repeated

*From a DJ's account of why echo-outs sound amateur: the algorithm cuts on
a random sample and starts the next track on a random sample; the tail
repeats garbage and the incoming song arrives mid-thought. And the DSP:
delayed kick under a new kick, repeat one as loud as the word, full-mix
echo. His test: mute the incoming record and listen to the echo alone — if
you cannot tell what it was on repeat two, the selector failed, not the
delay.* Everything below that a deck without stems can do:

- **Mid-only echo.** The delay's own low-pass is at 3 kHz now (was 6) and
  the deck's high-pass after it is at 200 Hz *before* the cut — swept there
  across the two-beat approach, not across the gap afterwards — so the delay
  never holds a kick and the repeats have no hats. As near to a vocal stem
  as this can get; measured: a 60 Hz thump's first repeat is under 30% of the
  thump, a 5 kHz hit's second repeat under 20% of the hit, an 800 Hz one's
  over 25%.
- **The first repeat under the word.** The ring is held at 0.6 (−4.4 dB)
  from the cut; a repeat as loud as the word reads as a glitch. Measured on
  a record with one hit before the line and a rest before that.
- **No echo of a bad word.** With lyrics, the throw is only planned when a
  line in reach is actually clean — a line's last word with the next line
  starting within 400 ms after the cut, or a rest. When none is, the pair
  is **filtered-cut** instead: the top rolled off from 20 kHz to 300 Hz over
  the last two beats, then stopped on the line, the new record in dry.
  Without lyrics the spans decide; spans unknown means no throw.
- **The new record lands on its first line** when that comes within sixteen
  bars of its mix-in: the downbeat the line sits on. "I want you to stay" is
  the record; it should answer the echo, not begin.

Not done, because it needs stems: echoing the vocal alone. And wordplay —
last word of one record a cousin of the first hook of the next — needs the
lyrics' *words*, not their timings; it is a different feature.

## The lyrics as the map, and an escape that plays on

Two more, after a cut fell between two words of one line and a record was
escaped from before half of it had played:

- **Synced lyrics place a cut.** The server's vocal spans say where
  *somebody* is singing; the record's own `.lrc` says where each line
  starts, which is the finer map. With lyrics loaded, a cut is placed on the
  latest phrase line (inside the hook, as before) that is not mid-line: within
  400 ms *before* a line starts — the previous line's last word is done — or
  in a rest of more than eight seconds since the last line started, or after
  the last line. The spans decide only when there are no lyrics to read. The
  app fetches the lyrics of the record playing and the next on every track
  change while Auto DJ is on, so the decks have them when the hand-over is
  booked.
- **An escape leaves late.** The play window — the 60% target, the end of the
  hook nearest it — exists for a *mix*: the next record arrives under this
  one before it winds down. An echo-out brings nothing in under anything, so
  there is no reason to leave early: when the record queued next cannot be
  mixed in, the exit is the end of the **last** hook instead, and the set
  escapes from there. Decided against the record actually queued, once its
  grid and arrangement have arrived, and remembered per pair.

## Shelved

*2026-10-22.* Auto DJ is switched off and hidden on both apps. Every round
above made one mechanism measurably right, and the whole still did not sound
like a DJ. The ceiling is not a missing rule:

- **No stems.** A DJ, or Apple's AutoMix, can take the vocal or the drums of
  one record on their own. The decks can only filter the whole mix, so two
  vocal records can never be blended and most pairs end in a cut or a throw.
- **Coarse measurements.** Sections and vocal spans are blocks of time, not
  the song as a listener hears it; the rules were guessing from them.
- **The library.** Mixing works on club records — steady tempo, long
  instrumental intros and outros. Vocal pop and rock at different tempi and
  keys is the hardest case there is.

Nothing was deleted. `AutoDJPreference.isAvailable` (iOS) and
`AOIDE_AUTO_DJ_AVAILABLE` (desktop) are `false`; with them off the switch is
not shown and the setting reads as off whatever an old install stored, so the
decks, the planner, the set programmer and the sidecar's beat-grid and
arrangement fetches all stay idle. The tests still run. Setting either flag to
`true` brings it all back. What came out of the work and stays in use:
Infinity choosing from the whole library on the server, Share Diagnostics,
and the clock and booking fixes in the decks.

What would change the verdict: per-track stems (on-device separation or a
sidecar job), so a throw can be the vocal alone and a blend can keep one
record's drums under the other's voice.
