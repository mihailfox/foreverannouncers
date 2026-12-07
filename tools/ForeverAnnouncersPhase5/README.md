# Forever Announcers — Phase 5 Compatibility Diagnostics

This is a **separate, opt-in companion addon**. It does not change the production announcers and does not attempt to read aura fields while aura access is restricted.

## Install

1. Copy the `ForeverAnnouncersPhase5` folder into your WoW Forever `Interface/AddOns` directory.
2. Make sure both `ForeverAnnouncers` and `ForeverAnnouncersPhase5` are enabled.
3. Run `/reload`.
4. Run `/fa5 status` and confirm the client build and API availability are reported.

## What it records

The diagnostic keeps a bounded in-memory trace of:

- `ADDON_RESTRICTION_STATE_CHANGED(type, state)`, including a second sample after event dispatch.
- `PLAYER_REGEN_DISABLED` and `PLAYER_REGEN_ENABLED`.
- Player `UNIT_AURA` events, without reading the event's `updateInfo` payload.
- `LOSS_OF_CONTROL_ADDED`, group roster, world entry/exit, and addon blocked/forbidden events.
- `C_Secrets.ShouldAurasBeSecret()`.
- `C_Secrets.HasSecretRestrictions()`.
- `C_RestrictedActions.GetAddOnRestrictionState()` for restriction types 0–5.
- Global `InCombatLockdown()`, `C_RestrictedActions.InCombatLockdown()`, and `UnitAffectingCombat("player")` as separate values.

The scan command runs `AuraUtil.ForEachAura` only when `ShouldAurasBeSecret()` explicitly returns `false`. It counts callbacks but never inspects aura fields.

## Test sequence

1. **Out-of-combat baseline:** run `/fa5 status`, then `/fa5 scan`. Record the result.
2. **Start trace:** run `/fa5 start`.
3. **Combat transition:** enter real combat with a creature. Allow the game to apply or remove player auras, and trigger a Loss of Control event if practical. Do not rely on a training dummy unless it actually puts the character into combat.
4. **During combat:** run `/fa5 status`, then `/fa5 scan`. If aura restriction is active, the scan should report that it was skipped; it must not call aura enumeration.
5. **Combat end:** leave combat naturally. Wait for the restriction transition and any post-dispatch sample.
6. **Out-of-combat recovery:** run `/fa5 status` and `/fa5 scan` again. A safe scan should pass once `ShouldAurasBeSecret()` explicitly returns false.
7. **Finish:** run `/fa5 stop`, then `/fa5 report` to open the report viewer.

For the announcer behavior itself, set the three announcer output channels to **SELF** before testing, so test alerts stay local. Keep the companion addon enabled for the complete sequence.

## Expected observations

- The Combat restriction event should include an `Activating` state before it becomes active, and an `Inactive` state after deactivation. Numeric state values are printed with their names when recognized.
- `InCombatLockdown()`, `UnitAffectingCombat("player")`, the Combat restriction state, and `ShouldAurasBeSecret()` are logged separately. They are not assumed to be interchangeable.
- When `ShouldAurasBeSecret()` is true or unavailable, `/fa5 scan` must skip aura enumeration.
- After restriction removal, `/fa5 scan` should pass without an error.
- While restricted, `UNIT_AURA` is logged as an event only. Its update payload is deliberately ignored.

## Share the results

`/fa5 report` opens a scrollable window containing the client build and latest diagnostic records. Click **Copy report** to focus the report field and select all text, then press **Ctrl+C** to copy it. The initial `/fa5 status` output is still printed in chat.

WoW marks `CopyToClipboard()` as a protected API, so addon Lua cannot call it directly. The button therefore selects the complete report; the actual clipboard write is performed by the user's Ctrl+C keypress.

Include any Lua errors or taint warnings verbatim, plus the game build reported by the tool.

## Limits

This tool records actual client behavior but does not force restriction state or simulate combat. Results from the real WoW Forever client are required to complete Phase 5. The forced-restriction CVar names and their effect are build-dependent and are intentionally not changed by this addon.
