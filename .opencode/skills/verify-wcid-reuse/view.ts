export const title = "Where the hardware sends an offloaded flow";

const holder = (v, wcid) =>
  ({ Dst: "its own client", Other: "ANOTHER CLIENT", Free: "a WCID that nobody has" })[v.owner[wcid]];

export const state = (v) => {
  if (v.hw !== 0) return `Hardware sends the flow to ${holder(v, v.hw)}`;
  if (v.entry === "linked") return `Rule ready, it targets ${holder(v, v.entryWcid)}`;
  return "Flow in software";
};

// "The client" is the station Dst, which the flow goes to.
const name = (station) => (station === "Dst" ? "the client" : "another client");
const same = (a, b) => JSON.stringify(a) === JSON.stringify(b);

const steps = {
  r_idle: (v, to) =>
    to.pc.offload === "r_idle" ? "a DESTROY or STATS removes the rule" : "a REPLACE for the flow starts",
  r_seq: () => "REPLACE reads mtk_flow_flush_seq",
  r_find: (v, to) => `REPLACE ${to.reader ? "finds" : "does not find"} the client in sta_hash`,
  r_deflink: () => "REPLACE reads the client's deflink_id",
  r_link: () => "REPLACE reads msta->link[deflink_id]",
  r_idx: () => "REPLACE takes the WCID of that link",
  r_commit: (v, to) =>
    to.entry === "linked" ? "REPLACE commits the rule"
      : "REPLACE sees that mtk_flow_flush_seq changed, and does not link the rule",
  r_check: (v) =>
    v.seq === "changed" ? "(broken variant) REPLACE sees that mtk_flow_flush_seq changed, and removes the rule"
      : "(broken variant) REPLACE sees that mtk_flow_flush_seq did not change",
  p_bind: () => "a packet of the flow binds the rule in the PPE",
  rm_early: () => "(broken variant) the link is flushed before it is unlinked",
  rm_unlink: (v, to, p) =>
    same(v.link, to.link) ? null : `the driver unlinks a link of ${name(v.rs[p])}`,
  rm_deflink: (v, to, p) =>
    same(v.deflink, to.deflink) ? null : `the driver releases the default link of ${name(v.rs[p])}`,
  rm_flush: (v, to) => (same(v.seq, to.seq) ? null : "the flush increments mtk_flow_flush_seq"),
  rm_ppe: () => "mtk_ppe_flush_wcid() removes the rules of the WCID",
  rm_free: (v, to, p) =>
    same(v.owner, to.owner) ? "the driver keeps the WCID of the removed link"
      : `the driver frees a WCID of ${name(v.rs[p])}`,
  ad_next: (v, to, p) =>
    !same(v.owner, to.owner) ? `the driver gives a WCID to ${name(v.as[p])}`
      : !v.addFailed && to.addFailed ? `adding a link of ${name(v.as[p])} fails` : null,
  ad_deflink: (v, to, p) =>
    same(v.deflink, to.deflink) ? null : `the driver sets deflink_id of ${name(v.as[p])}`,
  ad_publish: (v, to, p) => `the driver publishes the link of ${name(v.as[p])}`,
  w_idle: (v, to) =>
    ({
      w_add: `${name(to.ws)} joins: sta_info_hash_add()`,
      w_sync: `${name(to.ws)} leaves: sta_info_hash_del()`,
      w_change: "mac80211 adds or removes a link of the client",
      w_replay: "ieee80211_reconfig() starts",
    })[to.pc.wiphy],
  w_added: (v, to) =>
    v.addFailed ? `mt7996_mac_sta_add() of ${name(v.ws)} fails`
      : `mt7996_mac_sta_add() of ${name(v.ws)} returns, sta->uploaded is ${to.pc.wiphy === "w_assoc" ? "not set yet" : "set"}`,
  w_assoc: (v, to) => `the ASSOC step of ${name(v.ws)} ${to.pc.wiphy === "w_unwind" ? "fails" : "is done, sta->uploaded is set"}`,
  w_unwind: (v) => `sta_info_insert_drv_state() unwinds: mt7996_mac_sta_remove() of ${name(v.ws)}`,
  w_unhash: (v) => `mac80211 gives up on ${name(v.ws)}: sta_info_hash_del()`,
  w_remove: (v) => `mt7996_mac_sta_remove() of ${name(v.ws)}`,
  w_change: () => "mt7996_mac_sta_change_links()",
  w_readd: (v) => `ieee80211_reconfig_stations() replays ${name(v.ws)}`,
  x_idle: () => "mt7996_mac_full_reset() takes wiphy_lock",
  x_lock: () => "the reset takes the mutex",
  x_sta: (v, to) => {
    const station = v.xtodo?.find((s) => !to.xtodo.includes(s));
    return station && v.hashed.includes(station)
      ? `the reset ${to.pc.reset === "x_sta" ? "skips" : "unlinks"} ${name(station)}` : null;
  },
  x_seq: () => "the reset increments mtk_flow_flush_seq",
  x_ppe: () => "the reset removes the rules of every station",
  x_mask: () => "mt76_reset_device() frees every WCID, then ieee80211_restart_hw()",
};

export const step = (action, from, to) => {
  const p = Object.keys(from.pc).find((q) => from.pc[q] === action);
  return steps[action]?.(from, to, p) ?? `(${action})`;
};
