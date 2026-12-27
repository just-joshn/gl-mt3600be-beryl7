----------------------------- MODULE WcidReuse -----------------------------
(* One offloaded flow to the Wi-Fi station Dst, while stations join, leave,  *)
(* change links, and the chip resets.  Each label is one step of the C code  *)
(* that another thread can see between.  SKILL.md maps labels to functions.  *)
EXTENDS Integers, Sequences, FiniteSets, TLC

CONSTANTS
    Wcids,           \* the WCIDs that stations can get
    Events,          \* what can happen: "mlo", Dst can be an MLO station,
                     \* "reset", the chip resets, and "assoc", a station is
                     \* added that is associated already
    Fails,           \* what can fail: "link", adding a link of a station,
                     \* and "assoc", the ASSOC step of a station that is added
    Edits            \* {} is the code as it is, see SKILL.md for the others

Dst      == "Dst"    \* the station that the flow goes to
Other    == "Other"  \* any other station, it only competes for WCIDs
Stations == {Dst, Other}
Links    == {0, 1}
NoLink   == 15       \* IEEE80211_LINK_UNSPECIFIED
NoWcid   == 0
Free     == "Free"

WcidsAlike == Permutations(Wcids)

Has(edit) == edit \in Edits
First(S)  == CHOOSE x \in S : \A y \in S : x <= y

(* --algorithm WcidReuse {
variables
    \* mac80211
    hashed = {};                                  \* stations in local->sta_hash
    uploaded = {};                                \* stations in local->sta_list with sta->uploaded
    mlo    = FALSE;                               \* Dst is an MLO station, Other never is
    wanted = [s \in Stations |-> {}];             \* links that mac80211 gave the station
    restart = FALSE;                              \* ieee80211_restart_hw() was called
    \* mt7996
    mutex   = FALSE;                              \* dev->mt76.mutex
    owner   = [w \in Wcids |-> Free];             \* dev->mt76.wcid_mask, and for whom
    link    = [s \in Stations |-> [l \in Links |-> FALSE]];  \* msta->link[l] is set
    idx     = [s \in Stations |-> [l \in Links |-> NoWcid]]; \* msta_link->wcid.idx
    valid   = [s \in Stations |-> [l \in Links |-> FALSE]];  \* msta_link->wcid.link_valid
    deflink = [s \in Stations |-> NoLink];        \* msta->deflink_id
    addFailed = FALSE;                            \* return value of AddLinks
    \* mtk_ppe
    seq = "unread";       \* mtk_flow_flush_seq against the flush_seq of the REPLACE
                          \* that runs: unread, same, or changed
    entry     = "none";   \* the flow's mtk_flow_entry: none, linked in foe_flow, or stale
    entryWcid = NoWcid;   \* entry->wcid
    hw        = NoWcid;   \* the WCID in the bound PPE entry, which the hardware sends to
    \* RCU
    reader = FALSE;       \* the REPLACE is in rcu_read_lock()
    grace  = FALSE;       \* synchronize_net() still waits for that reader

macro PpeFlush(hit) {     \* mtk_ppe_flush_wcid(), all under ppe_lock
    if (entry = "linked" /\ hit) {
        hw := NoWcid;
        if (~Has("flush-keeps-entry-linked")) entry := "stale";
    }
}
macro Bump() {            \* atomic_inc_return(&mtk_flow_flush_seq)
    if (seq = "same" /\ ~Has("flush-without-seq")) seq := "changed";
}
macro Lock() { await ~mutex; mutex := TRUE }
macro Done() { ws := Dst; addFailed := FALSE }

\* mt7996_mac_sta_flush_wed()
procedure FlushWed(fs = Dst, flinks = {}) variables fl = 0; {
fl_next:
    while (flinks # {}) {
        fl := First(flinks);
        flinks := flinks \ {First(flinks)};
        if (link[fs][fl]) {
fl_seq:     Bump();
fl_ppe:     PpeFlush(entryWcid = idx[fs][fl]);
        }
    };
    return;
}

\* mt7996_mac_sta_remove_link() for each link, rfree is its argument "flush"
procedure RemoveLinks(rs = Dst, rlinks = {}, rfree = FALSE) variables rl = 0; {
rm_next:
    while (rlinks # {}) {
        rl := First(rlinks);
        rlinks := rlinks \ {First(rlinks)};
        if (link[rs][rl]) {
            if (rfree) link[rs][rl] := FALSE;     \* rcu_assign_pointer(.., NULL)
rm_deflink: if (valid[rs][rl]) {
                valid[rs][rl] := FALSE;           \* only read under the mutex
                if (deflink[rs] = rl) {           \* mt7996_sta_deflink_release()
                    deflink[rs] := NoLink;
rm_seclink:         if (link[rs][1 - rl] /\ valid[rs][1 - rl]) deflink[rs] := 1 - rl;
                }
            };
rm_flush:   if (Has("flush-in-remove-link")) {
                Bump();
rm_ppe:         PpeFlush(entryWcid = idx[rs][rl]);
            };
rm_free:    if (rfree) owner[idx[rs][rl]] := Free;  \* mt76_wcid_mask_clear()
        }
    };
    return;
}

\* mt7996_mac_sta_add_links()
procedure AddLinks(as = Dst, alinks = {})
    variables al = 0; aw = NoWcid; created = {}; returned = {}; {
ad_next:
    while (alinks # {}) {
        al := First(alinks);
        alinks := alinks \ {First(alinks)};
        if (link[as][al]) {
            valid[as][al] := TRUE;
            if (deflink[as] = NoLink) deflink[as] := al;
            returned := returned \cup {al};
        } else {
            either {
                await "link" \in Fails;
                addFailed := TRUE;
                goto ad_unlink;
            } or {                                \* mt7996_mac_sta_init_link()
                with (w \in {x \in Wcids : owner[x] = Free}) {
                    aw := w;
                    owner[w] := as;               \* mt7996_wcid_alloc()
                };
ad_deflink:     if (deflink[as] = NoLink) deflink[as] := al;
ad_idx:         idx[as][al] := aw;
                valid[as][al] := (as = Dst /\ mlo);
ad_publish:     link[as][al] := TRUE;             \* rcu_assign_pointer(msta->link[])
                created := created \cup {al};
            }
        }
    };
    return;
ad_unlink:
    call RemoveLinks(as, created, TRUE);
ad_return:
    call RemoveLinks(as, returned, FALSE);
ad_failed:
    return;
}

\* mtk_flow_offload_cmd() for the flow, serialized by mtk_flow_offload_mutex
process (offload = "offload") variables pl = 0; pw = NoWcid; {
r_idle:
    while (TRUE) {
        either {                                  \* mtk_flow_offload_replace()
            await entry # "linked";
            entry := "none";                      \* frees a stale entry
            entryWcid := NoWcid;
r_seq:      seq := "same";                        \* flush_seq = atomic_read()
r_find:     if (Dst \notin hashed) goto r_fail;   \* sta_info_get()
            else reader := TRUE;
r_deflink:  pl := deflink[Dst];                   \* mt7996_net_fill_forward_path()
            if (pl = NoLink) { reader := FALSE; grace := FALSE; goto r_fail };
r_link:     if (~link[Dst][pl]) { reader := FALSE; grace := FALSE; goto r_fail };
r_idx:      pw := idx[Dst][pl];
            reader := FALSE; grace := FALSE;
r_commit:   if (Has("seq-after-resolve")) seq := "same";
            if (~(Has("recheck-under-ppe-lock") /\ seq = "changed")) {
                entry := "linked";                \* mtk_foe_entry_commit()
                entryWcid := pw;
            };
r_check:    if (seq = "changed" /\ ~Has("no-recheck") /\ entry # "none") {
                entry := "none";                  \* mtk_flow_entry_remove()
                entryWcid := NoWcid;
                hw := NoWcid;
            };
r_fail:     seq := "unread";
            pl := 0;
            pw := NoWcid;
        } or {                                    \* _destroy(), or _stats() of a stale entry
            await entry # "none";
            entry := "none";
            entryWcid := NoWcid;
            hw := NoWcid;
        }
    }
}

\* A packet of the flow reaches the CPU: __mtk_ppe_check_skb(), under ppe_lock
process (packet = "packet") {
p_bind:
    while (TRUE) {
        await entry = "linked" /\ hw = NoWcid;
        hw := entryWcid;
    }
}

\* mac80211, which holds wiphy_lock over each of these
process (wiphy = "wiphy") variables ws = Dst; new = {}; todo = {}; {
w_idle:
    while (TRUE) {
        either {                                  \* sta_info_insert_finish()
            with (s \in Stations \ hashed) {
                ws := s;
                with (m \in IF s = Dst /\ "mlo" \in Events THEN BOOLEAN ELSE {FALSE};
                      l \in IF m THEN Links ELSE {0}) {  \* one link, others come later
                    if (s = Dst) mlo := m;
                    wanted[s] := {l};
                }
            };
            hashed := hashed \cup {ws};           \* sta_info_hash_add()
w_add:      Lock();                               \* mt7996_mac_sta_add()
            deflink[ws] := NoLink;
            addFailed := FALSE;
w_links:    call AddLinks(ws, wanted[ws]);
w_added:    mutex := FALSE;
            if (addFailed) goto w_unhash;
            else either { uploaded := uploaded \cup {ws}; Done(); goto w_idle }
                 or await "assoc" \in Events;
w_assoc:    await ~mutex;                         \* mt7996_mac_sta_event()
            either { uploaded := uploaded \cup {ws}; Done(); goto w_idle }
            or await "assoc" \in Fails;
w_unwind:   Lock();                               \* mt7996_mac_sta_remove()
            call FlushWed(ws, Links);
w_undo:     call RemoveLinks(ws, Links, TRUE);
w_undone:   mutex := FALSE;
w_unhash:   hashed := hashed \ {ws};              \* out_remove
            grace := reader;
w_unsync:   await ~grace;
            goto w_gone;
        } or {                                    \* __sta_info_destroy()
            with (s \in hashed) {
                ws := s;
                hashed := hashed \ {s};
                uploaded := uploaded \ {s};
            };
            grace := reader;
w_sync:     await ~grace;                         \* synchronize_net()
w_remove:   Lock();                               \* mt7996_mac_sta_remove()
            if (~Has("no-flush-on-leave")) call FlushWed(ws, Links);
w_unlink:   call RemoveLinks(ws, Links, TRUE);
w_removed:  mutex := FALSE;
w_gone:     wanted[ws] := {};                     \* the station's memory is freed
            idx[ws] := [l \in Links |-> NoWcid];
            valid[ws] := [l \in Links |-> FALSE];
            deflink[ws] := NoLink;
            if (ws = Dst) mlo := FALSE;
            Done();
        } or {                                    \* mt7996_mac_sta_change_links()
            await Dst \in hashed /\ mlo;
            ws := Dst;
            \* links come or go, never both in one call
            with (n \in {x \in SUBSET Links \ {{}, wanted[Dst]} :
                            x \subseteq wanted[Dst] \/ wanted[Dst] \subseteq x}) new := n;
w_change:   Lock();
            addFailed := FALSE;
            if (Has("change-links-flushes-first")) call FlushWed(ws, wanted[ws] \ new);
w_drop:     call RemoveLinks(ws, wanted[ws] \ new, FALSE);
w_flush:    if (~Has("change-links-flushes-first")) call FlushWed(ws, wanted[ws] \ new);
w_grow:     call AddLinks(ws, new \ wanted[ws]);
w_grown:    if (~addFailed) {
                either wanted[ws] := new;
                or {                              \* mt7996_mac_sta_links_sync() fails
                    await "link" \in Fails;
                    call RemoveLinks(ws, new \ wanted[ws], FALSE);
                }
            };
w_changed:  mutex := FALSE;
            new := {};
            Done();
        } or {                                    \* ieee80211_reconfig()
            await restart;
            restart := FALSE;
            todo := uploaded;
w_replay:   while (todo # {}) {
                with (s \in todo) { ws := s; todo := todo \ {s} };
w_readd:        Lock();                           \* mt7996_mac_sta_add()
                deflink[ws] := NoLink;
                addFailed := FALSE;
w_relink:       call AddLinks(ws, wanted[ws]);
w_readded:      mutex := FALSE;
            };
            Done();
        }
    }
}

\* mt7996_mac_full_reset(), which does not hold wiphy_lock here
process (reset = "reset") variables xtodo = {}; {
x_idle:
    while (TRUE) {
        await "reset" \in Events;
        Lock();
        xtodo := Stations;
x_early: if (Has("reset-flushes-first")) {
            Bump();
x_early_ppe: PpeFlush(TRUE);
        };
x_sta:  while (xtodo # {}) {                      \* mt7996_mac_reset_sta_iter()
            with (s = IF Dst \in xtodo THEN Dst ELSE Other) {
                xtodo := xtodo \ {s};
                if (s \in uploaded \/ Has("reset-walks-wcid-table")) call RemoveLinks(s, Links, TRUE);
            }
        };
x_seq:  if (~Has("reset-flushes-first")) {
            Bump();
x_ppe:      PpeFlush(TRUE);                       \* wcid -1, every station
        };
x_mask: owner := [w \in Wcids |-> Free];          \* mt76_reset_device()
        mutex := FALSE;
        restart := TRUE;
    }
}
} *)

\* BEGIN TRANSLATION
\* END TRANSLATION

ReplaceUnfinished == pc["offload"] = "r_check"

(* The hardware never sends the flow to a WCID that another station has.     *)
NeverToOtherStation == hw = NoWcid \/ owner[hw] # Other

(* The same, except while a REPLACE is between its commit and its recheck.   *)
NeverToOtherStationOnceSettled == ReplaceUnfinished \/ NeverToOtherStation

(* With no station change and no REPLACE under way, an offloaded flow goes   *)
(* to a link that the station still has.                                     *)
NeverToDeadLink ==
    \/ ReplaceUnfinished
    \/ mutex
    \/ pc["wiphy"] # "w_idle"
    \/ entry # "linked"
    \/ \E l \in Links : /\ link[Dst][l]
                        /\ idx[Dst][l] = entryWcid
                        /\ mlo => valid[Dst][l]
=============================================================================
