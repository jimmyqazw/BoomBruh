#!/usr/bin/env python3
"""每場連線量測的報表（T-741，欄位見 docs/net_metrics/）。

  tools/net_report.py <資料夾>                       印出報表，並把每張表存成 <資料夾>/csv/*.csv
  tools/net_report.py <資料夾> --by device_class     玩家端的數字再依裝置分開
                                                     （也可用 region、net_type、build_id、variant、people、map_id、mode_id）
"""
import argparse
import collections
import csv
import glob
import json
import os
import sys

ENOUGH = 30  # 少於這麼多筆，數字只供參考


def read(folder):
    tables, broken = collections.defaultdict(list), 0
    for path in sorted(glob.glob(os.path.join(folder, "*.jsonl"))):
        for line in open(path, encoding="utf-8", errors="replace"):
            try:
                row = json.loads(line)
                tables[row["table"]].append(row)
            except (ValueError, KeyError, TypeError):
                broken += 1  # 程式被強制結束時，最後一行可能只寫了一半
    return tables, broken


def save(tables, folder):
    os.makedirs(folder, exist_ok=True)
    first = ["run_id", "room_uid", "round_uid", "seat_id", "conn_epoch", "player_uid", "process_uid", "row_seq", "mono_us"]
    for name, rows in tables.items():
        if not name.replace("_", "").isalnum():
            continue
        keys = {key for row in rows for key in row} - {"table"}
        order = [key for key in first if key in keys] + sorted(keys - set(first))
        with open(os.path.join(folder, name + ".csv"), "w", encoding="utf-8-sig", newline="") as file:
            out = csv.DictWriter(file, order, extrasaction="ignore")
            out.writeheader()
            for row in rows:
                # 玩家送來的文字不能被試算表當成公式。
                out.writerow({k: "'" + v if isinstance(v, str) and v[:1] in "=+-@" else v for k, v in row.items()})


def share(values, part):
    values = sorted(v for v in values if v is not None)
    return values[int((len(values) - 1) * part)] if values else None


def ratio(some, all_, times=1.0):
    return some * times / all_ if all_ else None


def total(rows, key):
    return sum(row.get(key) or 0 for row in rows)


def bad_reasons(row, slow_rounds):
    """上線總指標 bad_match_pct 的條件；沒量到的不算差。"""
    out = []
    if (row.get("felt_delay_p95_ms") or 0) > 200:
        out.append("延遲")
    if max(row.get("loss_up_pct") or 0, row.get("loss_down_pct") or 0) > 5:
        out.append("丟包")
    if (row.get("gaps_500") or 0) >= 2:
        out.append("斷訊")
    if (row.get("fight_s") or 0) >= 5 and row["own_jerks_fight"] / row["fight_s"] > 5:
        out.append("近身急跳")
    if (row.get("played_s") or 0) > 0 and row.get("big_corrections", 0) * 600 / row["played_s"] > 3:
        out.append("大幅拉回")
    if row.get("round_uid") in slow_rounds:
        out.append("慢動作")
    return out


def client_numbers(rows, slow_rounds):
    fight, played = total(rows, "fight_s"), total(rows, "played_s")
    n = len(rows)
    return [
        ("bad_match_pct", "差體驗玩家場次", ratio(sum(bool(bad_reasons(r, slow_rounds)) for r in rows), n, 100), "%", "≤5", n),
        ("felt_delay_p50_ms", "操作延遲中位數", share([r.get("felt_delay_p50_ms") for r in rows], 0.5), "ms", "≤100", n),
        ("felt_delay_p95_ms", "操作延遲 P95（各場中位數）", share([r.get("felt_delay_p95_ms") for r in rows], 0.5), "ms", "≤150", n),
        ("rtt_p50_ms", "網路來回中位數", share([r.get("rtt_p50_ms") for r in rows], 0.5), "ms", "≤60", n),
        ("fight_jerks_per_s", "近身每秒急跳", ratio(total(rows, "own_jerks_fight"), fight), "次", "", n),
        ("hits_taken_per_min", "每分鐘挨打（挨打本來就會急跳）", ratio(total(rows, "hits_taken"), played, 60), "次", "", n),
        ("run_jerks_per_min", "跑步每分鐘急跳", ratio(total(rows, "own_jerks_run"), played - fight, 60), "次", "≤6", n),
        ("large_corrections", "每 10 分鐘大幅拉回", ratio(total(rows, "big_corrections"), played, 600), "次", "≤1", n),
        ("wrong_guess_pct", "先顯示卻沒發生", ratio(total(rows, "wrong_guesses"), total(rows, "guesses"), 100), "%", "≤2", total(rows, "guesses")),
        ("events_late_p95_ms", "事件遲到 P95（各場中位數）", share([r.get("events_late_p95_ms") for r in rows], 0.5), "ms", "≤50", n),
        ("fps_by_device", "平均幀率（中位數）", share([r.get("fps_avg") for r in rows], 0.5), "FPS", "手機 ≥50", n),
        ("fps_worst", "平均幀率（最差 5%）", share([r.get("fps_avg") for r in rows], 0.05), "FPS", "", n),
        ("load_over_countdown_pct", "載入超過倒數", ratio(sum((r.get("load_s") or 0) > 3 for r in rows), n, 100), "%", "≤1", n),
    ]


def server_numbers(t):
    out = []
    links, health = t["server_link"], [r for r in t["server_health"] if "steps_per_s" in r]
    sees = [r["sees_back_ms"] for r in links if "sees_back_ms" in r]
    out.append(("world_age_ms", "玩家所見落後 P95", share(sees, 0.95), "ms", "≤150", len(sees)))
    steps = sum(r["steps_per_s"] * r["window_us"] / 1e6 for r in health)
    out.append(("slow_motion_pct", "慢動作時間", ratio(sum(r["steps_per_s"] < 118 for r in health), len(health), 100), "%", "≤0.1", len(health)))
    out.append(("over_budget_pct", "超時步", ratio(total(health, "over_budget_steps"), steps, 100), "%", "≤0.1", len(health)))
    stolen = [r["steal_pct"] for r in t["server_health"] if "steal_pct" in r]
    out.append(("steal_pct", "被主機搶走的 CPU（P95）", share(stolen, 0.95), "%", "≤1", len(stolen)))
    out.append(("egress_mbps", "每個房間送出", ratio(total(health, "tx_bytes") * 8, total(health, "window_us")), "Mbps", "", len(health)))

    rounds = collections.defaultdict(dict)
    for row in t["server_round"]:
        rounds[row["round_uid"]].setdefault(row["phase"], row)
    broken = {r.get("room_uid") for r in t["server_room"] if r["phase"] in ("crash", "lobby_lost")}
    started = {uid: r for uid, r in rounds.items() if "start" in r}
    ends = collections.Counter()
    hours = 0.0
    for r in started.values():
        end = r.get("finish") or r.get("abort")
        why = end.get("end_reason") if end else ("crash" if r["start"].get("room_uid") in broken else "still_running")
        ends[why] += 1
        if end:
            hours += r["start"]["people"] * (end["tick"] - r["start"]["tick"]) / 120 / 3600
    judged = sum(n for why, n in ends.items() if why not in ("still_running", "everyone_left"))
    out.append(("valid_finish_pct", "有效完賽", ratio(ends["finished"], judged, 100), "%", "≥99.9", judged))
    out.append(("gb_per_player_hour", "每人每小時流量", ratio(total(health, "tx_bytes") / 1e9, hours), "GB", "", len(started)))
    used = [r["cpu_pct"] * r["cpu_cores"] / 100 for r in health if "cpu_pct" in r]
    out.append(("cores_per_room", "每房核心數", ratio(sum(used), len(used)), "核心", "≤0.5", len(used)))

    holes = collections.defaultdict(dict)
    for row in t["server_seat"]:
        holes[row["outage_id"]][row["reason"]] = row
    lost = {uid: h for uid, h in holes.items() if "silence" in h and ("restored" in h or "timeout" in h)}
    out.append(("restore_pct", "斷訊後回到比賽", ratio(sum("restored" in h for h in lost.values()), len(lost), 100), "%", "≥99", len(lost)))
    again = [(h["restored"]["rejoin_rx_us"] - h["restored"]["lost_us"]) / 1e6 for h in lost.values() if "rejoin_rx_us" in h.get("restored", {})]
    out.append(("rejoin_age_s", "失聯到重連要求（中位數）", share(again, 0.5), "秒", "", len(again)))

    ready = {}
    for row in t["server_room"]:
        if row["phase"] in ("spawn", "ready") and "room_uid" in row:
            ready.setdefault(row["room_uid"], {})[row["phase"]] = row["mono_us"]
    warm = [(r["ready"] - r["spawn"]) / 1e6 for r in ready.values() if len(r) == 2]
    out.append(("warm_refill_s", "補一個空房（P95）", share(warm, 0.95), "秒", "≤5", len(warm)))

    players = t["server_player"]
    judgedhits = total(players, "hits") + total(players, "grabs")
    out.append(("rewound_hit_pct", "只因回溯才打到", ratio(total(players, "hits_rewound"), judgedhits, 100), "%", "", judgedhits))
    quick, slow = [], []
    by_round = collections.defaultdict(list)
    for row in players:
        if row.get("is_person") and "sees_back_p50_ms" in row and "won" in row:
            by_round[row["round_uid"]].append(row)
    for rows in by_round.values():
        rows.sort(key=lambda r: r["sees_back_p50_ms"])
        half = len(rows) // 2
        if half:
            quick += [r["won"] for r in rows[:half]]
            slow += [r["won"] for r in rows[-half:]]
    gap = ratio(sum(quick), len(quick), 100) - ratio(sum(slow), len(slow), 100) if quick else None
    out.append(("delay_win_gap_pp", "低延遲比高延遲多贏", gap, "百分點", "±5", len(quick)))
    return out, ends


def session_numbers(t, slow_rounds):
    out = []
    tries = collections.defaultdict(dict)
    for row in t["client_session"]:
        tries[(row["process_uid"], row["request_id"])].setdefault(row["phase"], row["phase_us"])
    dialled = [p for p in tries.values() if "dial" in p and ("seated" in p or "refused" in p)]
    seated = [p for p in dialled if "seated" in p]
    out.append(("join_success_pct", "入房成功", ratio(len(seated), len(dialled), 100), "%", "≥99.5", len(dialled)))
    warm = {r["request_id"]: r.get("prewarmed") for r in t["server_room"] if r["phase"] == "assign" and "request_id" in r}
    times = {0: [], 1: []}
    for (_, request), p in tries.items():
        if "dial" in p and "seated" in p:
            times[0 if warm.get(request) == 0 else 1].append((p["seated"] - p["dial"]) / 1e6)
    out.append(("join_seconds", "入房耗時 P95（有空房）", share(times[1], 0.95), "秒", "≤2", len(times[1])))
    out.append(("join_seconds", "入房耗時 P95（等新房）", share(times[0], 0.95), "秒", "≤5", len(times[0])))
    back, since = [], {}
    for row in sorted(t["client_session"], key=lambda r: (r["process_uid"], r["phase_us"])):
        key = (row["process_uid"], row["request_id"])
        if row["phase"] == "lost":
            since[key] = row["phase_us"]
        elif row["phase"] == "back" and key in since:
            back.append((row["phase_us"] - since.pop(key)) / 1e6)
    out.append(("restore_s", "發現斷線到連回 P95", share(back, 0.95), "秒", "≤3", len(back)))

    starts = {}
    for row in t["run_config"]:
        if row.get("role") == "client" and row.get("prev_exit") not in (None, "unknown", "first_run"):
            starts[row["process_uid"]] = row["prev_exit"]
    crashed = sum(v.startswith("crash") for v in starts.values())
    out.append(("crash_free_pct", "上次沒有當機", ratio(len(starts) - crashed, len(starts), 100), "%", "≥99.5", len(starts)))

    left = {(r["round_uid"], r.get("seat_id")): r for r in t["server_player"]}
    gone = {True: [], False: []}
    for row in t["client_match"]:
        player = left.get((row["round_uid"], row["seat_id"]))
        if player and player.get("next_match") in ("yes", "no"):
            gone[bool(bad_reasons(row, slow_rounds))].append(player["next_match"] == "no")
    gap = ratio(sum(gone[True]), len(gone[True]), 100) - ratio(sum(gone[False]), len(gone[False]), 100) if gone[True] and gone[False] else None
    out.append(("leave_after_bad_pct", "差體驗後多離開", gap, "百分點", "", min(len(gone[True]), len(gone[False]))))
    return out


def regions(t):
    country = {r["process_uid"]: r.get("region") for r in t["run_config"] if r.get("role") == "client"}
    now = collections.defaultdict(list)
    for row in t["client_match"]:
        if "rtt_p50_ms" in row:
            now[row["process_uid"]].append(row["rtt_p50_ms"])
    probes = collections.defaultdict(lambda: collections.defaultdict(list))
    current = collections.defaultdict(list)
    for row in t["client_region"]:
        if "probe_ms" in row:
            probes[country.get(row["process_uid"])][row["region"]].append(row["probe_ms"])
    for process, values in now.items():
        current[country.get(process)].append(share(values, 0.5))
    lines = []
    for where, places in sorted(probes.items(), key=lambda item: str(item[0])):
        best, ms = min(((name, share(v, 0.5)) for name, v in places.items()), key=lambda item: item[1])
        have = share(current.get(where, []), 0.5)
        gain = "" if have is None else "，比現在省 %.0f ms（region_gain_ms）" % (have - ms)
        lines.append("- %s：最近的是 %s，%.0f ms（%d 次啟動）%s" % (where, best, ms, max(map(len, places.values())), gain))
    return lines


def show(title, numbers):
    print("\n## %s\n\n| 指標 | 數值 | 候選門檻 | 樣本 | 欄位 |\n|---|---|---|---|---|" % title)
    for key, name, value, unit, wanted, n in numbers:
        said = "沒有資料" if value is None else ("%.2f" % value).rstrip("0").rstrip(".") + " " + unit
        print("| %s | %s | %s | %d%s | %s |" % (name, said, wanted, n, "（太少）" if 0 < n < ENOUGH else "", key))


def main():
    ask = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ask.add_argument("folder")
    ask.add_argument("--by", choices=["device_class", "region", "net_type", "build_id", "variant", "people", "map_id", "mode_id"])
    asked = ask.parse_args()
    t, broken = read(asked.folder)
    if not t:
        sys.exit("這個資料夾沒有量測資料：" + asked.folder)
    save(t, os.path.join(asked.folder, "csv"))

    slow_rounds = {r["round_uid"] for r in t["server_health"] if r.get("round_uid") and r.get("steps_per_s", 120) < 118}
    matches = [r for r in t["client_match"] if (r.get("played_s") or 0) > 0]
    server, ends = server_numbers(t)
    people = {(r["round_uid"], r.get("seat_id")) for r in t["server_player"] if r.get("seat_id")}
    print("# 每場連線報表\n\n%d 場比賽，%d 個玩家場次，其中 %d 個有玩家端資料（玩家要打開「分享匿名遊玩數據」）。" % (sum(ends.values()), len(people), len(matches)))
    show("玩家體感", client_numbers(matches, slow_rounds))
    why = collections.Counter(reason for r in matches for reason in bad_reasons(r, slow_rounds))
    if why:
        print("\n差體驗的原因：" + "、".join("%s %d" % item for item in why.most_common()))
    show("進房、斷線與離開", session_numbers(t, slow_rounds))
    show("伺服器", server)
    print("\n比賽如何結束：" + "、".join("%s %d" % item for item in ends.most_common()))
    lines = regions(t)
    if lines:
        print("\n## 機房\n\n" + "\n".join(lines))
    if asked.by:
        about = {}
        for r in t["run_config"]:
            if r.get("role") == "client":
                about.setdefault(r["process_uid"], r)
        rounds = {r["round_uid"]: r for r in t["run_config"] if r.get("role") == "room" and r.get("round_uid")}
        counts = {r["round_uid"]: r["people"] for r in t["server_round"] if r["phase"] == "prepared"}
        groups = collections.defaultdict(list)
        for r in matches:
            key = counts.get(r["round_uid"]) if asked.by == "people" else (rounds if asked.by in ("map_id", "mode_id", "variant") else about).get(
                r["round_uid"] if asked.by in ("map_id", "mode_id", "variant") else r["process_uid"], {}).get(asked.by)
            groups[str(key)].append(r)
        for key, rows in sorted(groups.items(), key=lambda item: -len(item[1])):
            show("%s = %s" % (asked.by, key), client_numbers(rows, slow_rounds))

    # trace_drops：寫不出去的，加上每個程式流水號中間缺的。玩家端會缺斷線時送不到的。
    numbers = collections.defaultdict(set)
    for rows in t.values():
        for r in rows:
            numbers[r["process_uid"]].add(r["row_seq"])
    gaps = sum(max(n) - min(n) + 1 - len(n) for n in numbers.values())
    print("\n資料完整性（trace_drops）：寫入失敗 %d、流水號缺 %d、讀不懂的行 %d。CSV 在 %s" % (
        total(t["server_health"], "log_dropped"), gaps, broken, os.path.join(asked.folder, "csv")))


if __name__ == "__main__":
    main()
