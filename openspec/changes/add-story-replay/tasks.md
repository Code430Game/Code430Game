## 1. Progress
- [ ] 1.1 `StoryProgress.forget_story(pack_id, story_id)`: removes the story and its missions from `done` and saves; gated stories it opened stay complete or offered
- [ ] 1.2 `MissionRunner`: cancel that story's mission if one is under way, then refresh the offers so its first giver appears
- [ ] 1.3 Tests: a forgotten story is offered again; other stories and their gates are untouched; the save file no longer lists it; a guest can't forget

## 2. Packs tab
- [ ] 2.1 Each story pack lists its stories with their state; complete ones get Replay, with a confirm
- [ ] 2.2 Co-op guest: Replay greyed out with "The host's game decides"
- [ ] 2.3 Test: the button appears only for a complete story and replays it after the confirm

## 3. Checks
- [ ] 3.1 `scripts/ci-local.sh` passes
- [ ] 3.2 Deck: finish The Bone in gritty, Replay it, play it in clean
