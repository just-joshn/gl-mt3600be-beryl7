---
name: verify-wcid-reuse
description: Check with a TLA+ model that a hardware-offloaded flow never reaches the wrong Wi-Fi client after its WCID is reused, across station join, leave, MLO link changes and a chip reset. Use before and after a change to patch 958 (mtk_wed flush of PPE entries), patch 115 (mt7996 flush on station removal), or any patch or version bump that touches mtk_ppe, mtk_ppe_offload, mtk_wed, mt7996 station add, remove, link or full-reset code, WCID allocation, or how mac80211 inserts, destroys or replays stations.
---

# Verify WCID reuse under hardware offload

**Property:** the hardware never sends an offloaded flow to a WCID that belongs to another client.

**Harm if it breaks:** one Wi-Fi client receives another client's traffic, and the client that should get it receives nothing.

A PPE entry holds a WCID, which is a small number that the driver gives to a station link and reuses. The entry knows nothing about the station. So each path that frees a WCID has to remove the entries that use it, while a REPLACE on another CPU may be about to add one more. Patch 958 has the flush, the counter `mtk_flow_flush_seq` and the recheck. Patch 115 has the calls in the driver. The VM of `verify-beryl7` cannot run any of this code.

The model is [`WcidReuse.tla`](WcidReuse.tla), in PlusCal. TLC, the TLA+ model checker, tries every order of its steps.

## Run

From the repository root:

```sh
C=.opencode/skills/verify-wcid-reuse/scripts/check
$C
```

It takes 45 seconds on a 12-core Mac and exits 0 if all is as expected. It needs `git`, `curl`, `patch`, a `tar` that reads xz and zstd, Python 3.10 and Java 11 or later. The first run downloads the three source trees and tla2tools 1.7.4, checks their hashes, and keeps what it needs in `~/.cache/beryl7-wcid-reuse`.

It does two things, and you need both:

1. **`source`**: it applies this tree's patches, uncommitted ones included, to the pinned sources, and compares each function in [`covered`](covered) with its recorded hash. The model does not read C. This is the only thing that notices that the C changed.
2. **The model runs**: each other line has the name of the run, what it is, and how it ended. `ok` means that it ended as expected.

| Runs | Expected |
| --- | --- |
| `code`, `code-assoc` | The property holds. |
| `bug-1-assoc`, `bug-1-link`, `bug-2`, `bug-3` | It breaks. These are [bugs in the code as it is](#known-bugs). |
| The other seven | It breaks. Each one removes or reorders one step that the code needs, and shows that the model can still fail. |

`$C model fixed` runs the model with the known bugs fixed, where everything holds. It takes a minute. Run it when you fix one of them.

## Read a result

Read every result with `/statechart`, a pass too. `$C spec RUN DIR` writes the spec and config of one run to a directory for it. [`view.ts`](view.ts) has the plain words for its states and steps. A run that does not end as expected keeps its files and prints where they are.

TLC stops at the first property that breaks. If a line says `breaks NeverToDeadLink`, the traffic can still reach another client a few steps later. The chart shows each property on its own.

## When the code changed

The `source` line fails with `CHANGED` and a diff for each function that differs, or with `NEW` for a function that is not in the record and touches the state of the model. This is not a bug yet. It means that the model may describe code that no longer exists. The model runs still end as `ok`, and that says nothing about your change.

1. Read the diff. `$C source DIR` writes the patched files, so that you can read the whole function. The last column of `covered` says which labels of the model stand for it.
2. Decide if the change matters to the model. It does if it adds, removes, splits or reorders a step that reads or writes one of the variables below, or if it changes what a lock covers.
3. If it matters, change the model from the code, before you run it. One label is one step that another thread can see between. Do not shape it by what passes.
4. Run `$C model code code-assoc`, then `$C`. If it fails, see the next section.
5. If you added a step that the property needs, add an edit that breaks it, and a run in `RUNS` in `scripts/check` that expects the break.
6. Commit the patches, then run `$C sync`. It records the hashes and the commit. Run it only when the model describes that commit. For a `NEW` or renamed function, first write its line in `covered`, with `-` as the hash.

| Variable | In the code |
| --- | --- |
| `hashed`, `uploaded` | `local->sta_hash`, `sta->uploaded` for a station in `local->sta_list` |
| `mutex`, `owner` | `dev->mt76.mutex`, `dev->mt76.wcid_mask` and the station that a bit is for |
| `link`, `idx`, `valid`, `deflink` | `msta->link[]`, `wcid.idx`, `wcid.link_valid`, `msta->deflink_id` |
| `seq` | `mtk_flow_flush_seq` compared with the `flush_seq` of the running REPLACE |
| `entry`, `entryWcid`, `hw` | the `mtk_flow_entry` and its list, its WCID, and the WCID in the bound PPE entry |
| `reader`, `grace` | `rcu_read_lock()` of the REPLACE, and a `synchronize_net()` that waits for it |

| Process | Thread |
| --- | --- |
| `offload` | the flowtable worker: REPLACE, DESTROY and STATS |
| `packet` | a packet of the flow, which binds the entry |
| `wiphy` | mac80211 under `wiphy_lock`: add, remove, change links, replay after a restart |
| `reset` | `mt7996_mac_full_reset()` |

## A bug, or an error in the model

When `code` or `code-assoc` breaks, replay the counterexample against the C from `$C source DIR`, one step at a time. For each step, find the line, and check that nothing in the code stops it there: a lock that is held, a condition, an RCU grace period.

- **A step cannot happen in the code:** the model is wrong. Fix the model, and say in the report what was wrong.
- **Every step can happen:** it is a bug. Report it as steps in the code's words, with the harm. Do not weaken the property, and do not drop the step from the model.

`TLC FAILED` is neither. Read `tlc.out` in the directory that it prints.

A `bug-` run that holds means that the bug is fixed, or that the model lost the path to it. If you fixed it, do this:

1. Write the fix into the model as plain code, from the C, and remove its edit.
2. Set the expected result of the run to `True`.
3. Remove the bug from the section below.

## Properties

| Name in the model | It says |
| --- | --- |
| `NeverToOtherStation` | The property at every moment. The code does not have it, see bug 3. |
| `NeverToOtherStationOnceSettled` | The same, except while a REPLACE is between its commit and its recheck. |
| `NeverToDeadLink` | When no station change and no REPLACE is under way, an offloaded flow goes to a link that the client still has. If it breaks, the client's traffic goes nowhere. |

## Known bugs

These come from the model and from reading the C. Nobody has reproduced them on a router. In all of them the flow needs a REPLACE at the wrong moment.

1. **A WCID is freed without a flush after its link is gone.** `mt7996_mac_sta_remove_link()` frees it, and relies on its callers to flush. Two callers leave a gap. The wrong entry then stays until the flow ends or the other client leaves.
   - `bug-1-assoc`: the ASSOC step fails for a station that is added as associated. `sta_info_insert_drv_state()` calls `mt7996_mac_sta_remove()` while the station is still in `sta_hash`. A REPLACE after the flush and before the unlink still finds the WCID, and its recheck sees no change. The gap can contain MCU commands.
   - `bug-1-link`: after a reset, `mt7996_mac_sta_add_links()` creates one link of an MLO client and fails on the next. `error_unlink` frees the first WCID with no flush at all.
   - Fix in the model, `flush-in-remove-link`: flush in `mt7996_mac_sta_remove_link()`, after the link and `deflink_id` are cleared and before `mt76_wcid_mask_clear()`.
2. **A reset skips a station that is being added.** `bug-2`: a station that is added as associated takes `dev->mt76.mutex` twice, and `sta->uploaded` is set after the second time. If `mt7996_mac_full_reset()` gets the mutex in between, `ieee80211_iterate_stations_atomic()` skips the station, and `mt76_reset_device()` frees its WCID. `mt7996_mac_sta_add_links()` then finds the old link and keeps the WCID, which the next client also gets. This one hits all traffic of the client, not only offloaded flows. For an MLO client on a link other than 0, the ASSOC step succeeds after the reset without the firmware, because the interface has no links. For the others it depends on what the reloaded firmware answers, which the code does not show.
   - Fix in the model, `reset-walks-wcid-table`: unlink every station that has a link in `dev->mt76.wcid[]`, instead of the stations that mac80211 lists.
3. **A rule is used before its recheck.** `bug-3`: `mtk_foe_entry_commit()` links the entry before `mtk_flow_offload_replace()` compares `mtk_flow_flush_seq`. A packet can bind it in between. The recheck then removes it, so this is short unless the worker is preempted there.
   - Fix in the model, `recheck-under-ppe-lock`: compare under `ppe_lock`, before the entry is linked.

## Bounds

- One flow, to one station that is MLO with links 0 and 1, or not MLO. One other station, not MLO, that competes for WCIDs.
- Three WCIDs, which the model treats as alike.
- Any number of joins, leaves, link changes, resets and REPLACEs, in any order.

TLC covers every state within these bounds. It says nothing about more flows, stations or links.

## What it assumes

Check these when a patch changes the code that they are about.

- Memory is sequentially consistent. The code has `atomic_inc_return()`, `ppe_lock` and RCU for this.
- `mtk_flow_flush_seq` does not wrap within one REPLACE.
- A new WCID can be any free one. The driver takes the lowest that fits, so the model has more cases than the code.
- `sta->uploaded` is set in the same step as the last `mutex_unlock()` of the insert. A reset that takes the mutex then still has to restart the chip before it walks the stations.
- A WCID that `mt7996_mac_sta_remove_link()` keeps because of `sta_rec_active` or `sta_rec_reserved` is not used again before a reset. The model always frees it.
- `mt7996_mac_sta_change_links()` only adds or only removes links in one call.
- `mt7996_mac_reset_sta_iter()` runs for `Dst` before `Other`. The order does not matter, because the mutex is held.

## What it does not cover

- **Bridged flows.** `mtk_ppe_flush_wcid()` skips each entry that is not `MTK_FLOW_TYPE_L4`. By reading alone, an L2 flow to a client that left is not flushed. It needs `tc` flower offload, for example the package `bridger`.
- Frames that are already in the WDMA ring when the flush runs.
- WED reset and detach, module unload, a second WED device, and SCS.
- `mt7996_sta_tx_links_release()`, and the WCIDs of interfaces.
- That the C does what each step says. The hashes show that it did not change since someone read it.
- The hardware and the firmware. Only the router can show those, and the operator owns it.

## Record

[`covered`](covered) lists the 55 functions, with their files, hashes and labels, and the sync commit. This fork gets rebased, so that commit can be missing from a clone. The hashes still work then, but there is no diff to show.

When changes to the covered code were merged without this skill, use `/maintain-formal-verification-skill`.
