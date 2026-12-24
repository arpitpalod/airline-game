-- 0087: the consultant is told, in plain words, which levers stay off its list (card #130, spec 14.70).
-- The instructions (the playbook) are the active row of public.consultant_playbook, not code: consultant_start hands them
-- to the edge function. This adds section 19 to that row. It does not bump the version, so the version and topic checks
-- (checks_58, checks_61) keep their meaning. No game rule changes; no row of player_actions changes: the 18 actions the
-- consultant may recommend and the 25 refused rows stay as they are.
update public.consultant_playbook
   set body = body || $txt$


## 19. Never recommend: the player's own call

These levers are not yours to suggest. Never put one on your list of actions and never recommend it as a move: they are the player's own call, or the game refuses them. Fares set by hand and price tests (set_fares, start_price_test). Pilot pay and spare pilots (set_pilot_policy). The button Ready for the next week (set_ready). How a world's weeks move, the world's clock (set_turn_mode). Founding a world (create_world). Hiring or ending a consultant firm (hire_firm, end_hire). A new key to the door (hire_new_key). The three what-if quotes (lever_quote, rm_preview, connection_quote) change nothing: you may run one as a look-up to price a move that is on your list, but never recommend it as a move.
$txt$
 where version = (select max(version) from public.consultant_playbook where active)
   and body not like '%## 19. Never recommend%';
