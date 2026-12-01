// Excerpt from ShabbatApp.mc (Garmin Connect IQ, Monkey C).
// Finds the next Shabbat or holiday window (candle lighting -> Havdalah) from the cached times,
// including a multi-day holiday and the turn of the year. Ships with its own unit tests.
// Not a complete app: the rest of the source is private.

function isoPart(iso, start, finish) { return iso.substring(start, finish).toNumber(); }

function isoOrder(iso) {
    return isoPart(iso, 0, 4) * 10000 + isoPart(iso, 5, 7) * 100 + isoPart(iso, 8, 10);
}

function timeMinutes(hhmm) { return isoPart(hhmm, 0, 2) * 60 + isoPart(hhmm, 3, 5); }

// The next candle-lighting or Havdalah time from now.
function selectNextEvent(todayIso, nowMin, candles, havdalah) {
    var best = null;
    var bestIso = null;
    var bestMin = 0;
    var todayOrder = isoOrder(todayIso);
    var sets = [candles, havdalah] as Lang.Array<Lang.Dictionary>;
    var types = ["candles", "havdalah"];
    for (var s = 0; s < sets.size(); s++) {
        var bucket = sets[s] as Lang.Dictionary;
        var keys = bucket.keys() as Lang.Array<Lang.String>;
        for (var i = 0; i < keys.size(); i++) {
            var iso = keys[i];
            var hhmm = bucket.get(iso) as Lang.String or Null;
            if (hhmm == null || hhmm.length() < 5) { continue; }
            var minutes = timeMinutes(hhmm);
            var thisOrder = isoOrder(iso);
            if (thisOrder < todayOrder || (thisOrder == todayOrder && minutes < nowMin)) { continue; }
            if (best == null || thisOrder < isoOrder(bestIso) || (iso.equals(bestIso) && minutes < bestMin)) {
                best = {"type" => types[s], "iso" => iso, "hhmm" => hhmm};
                bestIso = iso;
                bestMin = minutes;
            }
        }
    }
    return best;
}

// The whole window around that event: its entry and its exit.
// Before Shabbat: the next entry and the first exit after it.
// During Shabbat or a holiday: the coming exit and the last entry before it.
function selectShabbatBlock(todayIso, nowMin, candles, havdalah) {
    var next = selectNextEvent(todayIso, nowMin, candles, havdalah);
    if (next == null) { return null; }

    var entry = null;
    var exit = null;
    if (next.get("type").equals("candles")) {
        entry = next;
        var candleOrder = isoOrder(entry.get("iso"));
        var candleMin = timeMinutes(entry.get("hhmm"));
        var keys = havdalah.keys() as Lang.Array<Lang.String>;
        for (var i = 0; i < keys.size(); i++) {
            var iso = keys[i];
            var hhmm = havdalah.get(iso) as Lang.String or Null;
            if (hhmm == null || hhmm.length() < 5) { continue; }
            var order = isoOrder(iso);
            var minutes = timeMinutes(hhmm);
            if (order < candleOrder || (order == candleOrder && minutes <= candleMin)) { continue; }
            if (exit == null || order < isoOrder(exit.get("iso")) ||
                (order == isoOrder(exit.get("iso")) && minutes < timeMinutes(exit.get("hhmm")))) {
                exit = {"type" => "havdalah", "iso" => iso, "hhmm" => hhmm};
            }
        }
    } else {
        exit = next;
        var exitOrder = isoOrder(exit.get("iso"));
        var exitMin = timeMinutes(exit.get("hhmm"));
        var keys = candles.keys() as Lang.Array<Lang.String>;
        for (var i = 0; i < keys.size(); i++) {
            var iso = keys[i];
            var hhmm = candles.get(iso) as Lang.String or Null;
            if (hhmm == null || hhmm.length() < 5) { continue; }
            var order = isoOrder(iso);
            var minutes = timeMinutes(hhmm);
            if (order > exitOrder || (order == exitOrder && minutes >= exitMin)) { continue; }
            if (entry == null || order > isoOrder(entry.get("iso")) ||
                (order == isoOrder(entry.get("iso")) && minutes > timeMinutes(entry.get("hhmm")))) {
                entry = {"type" => "candles", "iso" => iso, "hhmm" => hhmm};
            }
        }
    }
    return {"entry" => entry, "exit" => exit, "next" => next};
}

// ---------- unit tests (run in the Connect IQ simulator) ----------

(:test)
function testNextEventWeeklyBoundaries(logger) {
    var candles = {"2026-10-16" => "17:42", "2026-10-23" => "17:40"};
    var havdalah = {"2026-10-17" => "18:55"};
    Test.assertEqual(selectNextEvent("2026-10-11", 600, candles, havdalah).get("type"), "candles");
    Test.assertEqual(selectNextEvent("2026-10-16", 1000, candles, havdalah).get("type"), "candles");
    Test.assertEqual(selectNextEvent("2026-10-16", 1100, candles, havdalah).get("type"), "havdalah");
    Test.assertEqual(selectNextEvent("2026-10-17", 1100, candles, havdalah).get("type"), "havdalah");
    Test.assertEqual(selectNextEvent("2026-10-17", 1200, candles, havdalah).get("iso"), "2026-10-23");
    return true;
}

(:test)
function testNextEventHolidayBlockAndRollover(logger) {
    var candles = {"2026-12-31" => "16:10", "2027-01-02" => "16:12"};
    var havdalah = {"2027-01-02" => "17:20"};
    Test.assertEqual(selectNextEvent("2026-12-31", 900, candles, havdalah).get("hhmm"), "16:10");
    Test.assertEqual(selectNextEvent("2026-12-31", 1000, {"2026-12-31" => "16:10", "2027-01-02" => "16:12"}, havdalah).get("type"), "candles");
    Test.assertEqual(selectNextEvent("2026-12-31", 1000, {}, havdalah).get("type"), "havdalah");
    Test.assertEqual(selectNextEvent("2027-01-01", 1200, candles, havdalah).get("hhmm"), "16:12");
    Test.assertEqual(selectNextEvent("2026-10-31", 1200, {"2026-11-01" => "16:20"}, {}).get("iso"), "2026-11-01");
    Test.assertEqual(selectNextEvent("2027-01-03", 0, {}, {}), null);
    return true;
}

(:test)
function testSelectShabbatBlock(logger) {
    var candles = {"2026-10-16" => "17:42", "2026-10-23" => "17:40"};
    var havdalah = {"2026-10-17" => "18:55", "2026-10-24" => "18:50"};
    var block = selectShabbatBlock("2026-10-12", 600, candles, havdalah);
    Test.assertEqual(block.get("entry").get("iso"), "2026-10-16");
    Test.assertEqual(block.get("exit").get("iso"), "2026-10-17");
    block = selectShabbatBlock("2026-10-16", 1000, candles, havdalah);
    Test.assertEqual(block.get("entry").get("hhmm"), "17:42");
    Test.assertEqual(block.get("exit").get("hhmm"), "18:55");
    block = selectShabbatBlock("2026-10-16", 1100, candles, havdalah);
    Test.assertEqual(block.get("exit").get("iso"), "2026-10-17");
    block = selectShabbatBlock("2026-10-17", 1100, candles, havdalah);
    Test.assertEqual(block.get("exit").get("hhmm"), "18:55");
    block = selectShabbatBlock("2026-10-17", 1200, candles, havdalah);
    Test.assertEqual(block.get("entry").get("iso"), "2026-10-23");
    Test.assertEqual(selectShabbatBlock("2026-10-12", 600, {}, {}), null);
    block = selectShabbatBlock("2026-10-12", 600, {}, {"2026-10-17" => "18:55"});
    Test.assertEqual(block.get("entry"), null);
    Test.assertEqual(block.get("exit").get("hhmm"), "18:55");
    // A two-day holiday: entry Thursday, exit Saturday night.
    var chagCandles = {"2026-09-24" => "18:01"};
    var chagHavdalah = {"2026-09-26" => "19:12"};
    block = selectShabbatBlock("2026-09-24", 1000, chagCandles, chagHavdalah);
    Test.assertEqual(block.get("entry").get("iso"), "2026-09-24");
    Test.assertEqual(block.get("exit").get("iso"), "2026-09-26");
    return true;
}
