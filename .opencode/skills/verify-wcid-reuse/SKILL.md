---
name: verify-wcid-reuse
description: Check with a TLA+ model that a hardware-offloaded flow never reaches the wrong Wi-Fi client after its WCID is reused, across station join, leave, MLO link changes and a chip reset. Use before and after a change to patch 958 (mtk_wed flush of PPE entries), patch 115 (mt7996 flush on station removal), patch 141 (wiphy lock over a full reset), or any patch or version bump that touches mtk_ppe, mtk_ppe_offload, mtk_wed, mt7996 station add, remove, link or full-reset code, WCID allocation, or how mac80211 inserts, destroys or replays stations.
---

# Verify WCID reuse under hardware offload

**Property:** the hardware never sends an offloaded flow to a WCID that belongs to another client.

**Harm if it breaks:** one Wi-Fi client receives another client's traffic, and the client that should get it receives nothing.

A PPE entry holds a WCID, which is a small number that the driver gives to a station link and reuses. The entry knows nothing about the station. So each path that frees a WCID has to remove the entries that use it, while a REPLACE on another CPU may be about to add one more. Patch 958 has the flush and the counter `mtk_flow_flush_seq`, which `mtk_foe_entry_commit()` compares under `ppe_lock` before it links an entry. Patch 115 has the calls in the driver. Patch 141 keeps a chip reset out of a station insert. The VM of `verify-beryl7` cannot run any of this code.

The model is [`WcidReuse.tla`](WcidReuse.tla), in PlusCal. TLC, the TLA+ model checker, tries every order of its steps.

## Run

From the repository root:

```sh
C=.opencode/skills/verify-wcid-reuse/scripts/check
$C
```

It takes 15 seconds on a 12-core Mac and exits 0 if all is as expected. It needs `git`, `curl`, `patch`, a `tar` that reads xz and zstd, Python 3.10 and Java 11 or later. The first run downloads the three source trees and tla2tools 1.7.4, checks their hashes, and keeps what it needs in `~/.cache/beryl7-wcid-reuse`.

It does two things, and you need both:

1. **`source`**: it applies this tree's patches, uncommitted ones included, to the pinned sources, and compares each function in [`covered`](covered) with its recorded hash. The model does not read C. This is the only thing that notices that the C changed.
2. **The model runs**: each other line has the name of the run, what it is, and how it ended. `ok` means that it ended as expected.

| Runs | Expected |
| --- | --- |
| `code` | Both properties hold. |
| All others | It breaks. Each one undoes one step or one order that the code needs, and shows that the model can still fail. |

## Read a result

Read every result with `/statechart`, a pass too. `$C spec RUN DIR` writes the spec and config of one run to a directory for it. [`view.ts`](view.ts) has the plain words for its states and steps. A run that does not end as expected keeps its files and prints where they are.

TLC stops at the first property that breaks. If a line says `breaks NeverToDeadLink`, the traffic can still reach another client a few steps later. The chart shows each property on its own.

## When the code changed

The `source` line fails with `CHANGED` and a diff for each function that differs, or with `NEW` for a function that is not in the record and touches the state of the model. This is not a bug yet. It means that the model may describe code that no longer exists. The model runs still end as `ok`, and that says nothing about your change.

1. Read the diff. `$C source DIR` writes the patched files, so that you can read the whole function. The last column of `covered` says which labels of the model stand for it.
2. Decide if the change matters to the model. It does if it adds, removes, splits or reorders a step that reads or writes one of the variables below, or if it changes what a lock covers.
3. If it matters, change the model from the code, before you run it. One label is one step that another thread can see between. Do not shape it by what passes.
4. Run `$C model code`, then `$C`. If it fails, see the next section.
5. If you added a step that the property needs, add an edit that breaks it, and a run in `RUNS` in `scripts/check` that expects the break.
6. Commit the patches, then run `$C sync`. It records the hashes and the commit. Run it only when the model describes that commit. For a `NEW` or renamed function, first write its line in `covered`, with `-` as the hash.

| Variable | In the code |
| --- | --- |
| `hashed`, `uploaded` | `local->sta_hash`, `sta->uploaded` for a station in `local->sta_list` |
| `wiphyLock`, `mutex` | `wiphy_lock()`, `dev->mt76.mutex` |
| `owner` | `dev->mt76.wcid_mask` and the station that a bit is for |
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

When `code` breaks, replay the counterexample against the C from `$C source DIR`, one step at a time. For each step, find the line, and check that nothing in the code stops it there: a lock that is held, a condition, an RCU grace period.

- **A step cannot happen in the code:** the model is wrong. Fix the model, and say in the report what was wrong.
- **Every step can happen:** it is a bug. Report it as steps in the code's words, with the harm. Do not weaken the property, and do not drop the step from the model.

`TLC FAILED` is neither. Read `tlc.out` in the directory that it prints.

If another run holds, the model has lost the ability to fail in that way. Find out why before you trust `code`.

## Properties

| Name in the model | It says |
| --- | --- |
| `NeverToOtherStation` | The property above, at every moment. |
| `NeverToDeadLink` | When no station change is under way, an offloaded flow goes to a link that the client still has. If it breaks, the client's traffic goes nowhere. |

## What the code relies on

| The code has to | Runs that undo it |
| --- | --- |
| flush in `mt7996_mac_sta_remove_link()`, whoever calls it | `no-flush-in-remove-link-assoc`, `no-flush-in-remove-link-add` |
| flush after `msta->link[]` and `deflink_id` stop leading to the link | `flush-before-unlink`, `flush-before-unlink-mlo` |
| hold `wiphy_lock` over the whole of `mt7996_mac_full_reset()`, so that it cannot run inside a station insert | `reset-without-wiphy-lock` |
| compare `mtk_flow_flush_seq` under `ppe_lock`, before the entry is linked | `check-after-commit`, `no-seq-check` |
| read `mtk_flow_flush_seq` before it resolves the WCID | `seq-after-resolve` |
| increment `mtk_flow_flush_seq` in each flush | `flush-without-seq` |
| unlink a flushed entry from `foe_flow` | `flush-keeps-entry-linked` |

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
- mac80211 holds `wiphy_lock` over every call that adds, removes, changes or replays a station.
- A WCID that `mt7996_mac_sta_remove_link()` keeps because of `sta_rec_active` or `sta_rec_reserved` is not used again before a reset. The model always frees it.
- `mt7996_mac_sta_change_links()` only adds or only removes links in one call.
- `mt7996_mac_reset_sta_iter()` runs for `Dst` before `Other`. The order does not matter, because the mutex is held.

## What it does not cover

- **Bridged flows.** `mtk_ppe_flush_wcid()` skips each entry that is not `MTK_FLOW_TYPE_L4`. By reading alone, an L2 flow to a client that left is not flushed. It needs `tc` flower offload, for example the package `bridger`.
- Frames that are already in the WDMA ring when the flush runs.
- Frames that the hardware still sends to the WCID of a station that leaves, while `mt7996_mac_sta_rec_teardown()` removes its firmware record. The flush runs after that. The WCID is not free yet, so no other client gets them.
- WED reset and detach, module unload, a second WED device, and SCS.
- `mt7996_sta_tx_links_release()`, and the WCIDs of interfaces.
- That the C does what each step says. The hashes show that it did not change since someone read it.
- The hardware and the firmware. Only the router can show those, and the operator owns it.

## Record

[`covered`](covered) lists the 56 functions, with their files, hashes and labels, and the sync commit. This fork gets rebased, so that commit can be missing from a clone. The hashes still work then, but there is no diff to show.

When changes to the covered code were merged without this skill, use `/maintain-formal-verification-skill`.
