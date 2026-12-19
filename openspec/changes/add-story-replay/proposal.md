# Change: Replay a finished story

**Status: proposed 2026-12-18 (human, after finishing The Bone in gritty and finding no giver in
clean: "Is progress stored? I dont see the icon on clean." then, of a replay option: "It would
be a good thing to add to the game too.")**

## Why
Story progress is saved in `user://progress.json` (add-story-pack) and a finished story is never
offered again, in any tone. A player who finished The Bone in gritty can't see it in clean or
dystopia, or play it again, short of deleting the save file by hand. Playtests of each tone need
the same.

## What Changes
- The pause menu's Packs tab lists each story pack's stories with their state (not started, in
  progress, complete). A complete story gets a **Replay** button.
- Replay asks to confirm ("Play The Bone again? Your other stories are kept."), then forgets that
  story's missions and the story itself in the save, so its first mission's giver is offered
  again at once, in the current tone. Other stories, and any story whose gate it opened, stay
  as they are: replaying never locks anything again.
- A story's mission under way is cancelled first, as when the player quits it.
- In co-op only the host can replay (the host's progress decides what is offered); a guest sees
  the button greyed out with "The host's game decides".

## Impact
- Affected specs: missions (Stories and Gates: a new requirement, Replaying A Story).
- Affected code: `game/core/missions/story_progress.gd` (`forget_story`), `mission_runner.gd`
  (cancel and re-offer), `game/ui/pause/pause_menu.gd` (the Packs tab's story list), tests.
