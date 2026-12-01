// Excerpt from ShabbatApp.mc (Garmin Connect IQ, Monkey C): one request, then offline.
//
// On Shabbat the phone is off, so everything the watch needs is fetched in ONE Hebcal request
// on the start screen (through the paired phone) and kept in the watch's storage:
// the parasha or holiday name for each of the next 15 days, and every candle-lighting and
// Havdalah time in that window. Two weeks, not one, because a holiday next to Shabbat
// (Rosh Hashana, for example) can run for several days with no phone at all.
// The cache is reused while at least 7 days are left and the location/time settings are unchanged.
// Lines unrelated to the calendar are left out ("..."). The rest of the source is private.

function dateIsoOffset(daysAhead) {
    var today = Gregorian.info(Time.now(), Time.FORMAT_SHORT);
    var year = today.year;
    var month = today.month;
    var day = today.day;
    for (var i = 0; i < daysAhead; i++) {
        day++;
        if (day > daysInMonth(year, month)) {
            day = 1;
            month++;
            if (month > 12) { month = 1; year++; }
        }
    }
    return year.toString() + "-" + padTwo(month) + "-" + padTwo(day);
}

// Everything that changes the times. A different fingerprint means the cache is stale.
function settingsFingerprint() {
    var location = "city:" + currentSettings.get("CityId").toString();
    if (currentSettings.get("UseCustomLocation")) {
        location = "pos:" + currentSettings.get("CustomLat").toString() + "," +
            currentSettings.get("CustomLon").toString() + "," + currentSettings.get("CustomTzid").toString();
    }
    return location + "|b:" + currentSettings.get("CandleMinutes").toString() +
        "|H:" + currentSettings.get("HavdalahMode").toString() +
        "|m:" + currentSettings.get("HavdalahMinutes").toString();
}

// Start screen: use the cache, or fetch.
class StartupView extends Ui.View {
    // ...
    function onShow() {
        readSettings();
        updateParashaForToday();
        var fp = zmMeta.get("fp");
        var cacheTo = zmMeta.get("to");
        var valid = !zmanimDirty && zmCandles.size() > 0 && fp != null && fp.equals(settingsFingerprint()) &&
            cacheTo != null && daysBetween(currentDateIso(), cacheTo.toString()) >= 7;
        if (valid) { parashaLoadComplete = true; recomputeNextEvent(); Ui.requestUpdate(); return; }
        parashaLoadComplete = false;
        if (parashaLoader == null) { parashaLoader = new ParashaLoader(); }
        parashaLoader.fetch();
    }
    // ...
}

class ParashaLoader {
    function fetch() {
        var loc = getLocationParameters();   // a GeoNames city id, or custom coordinates + time zone
        if (loc == null) { statusText = "Check location settings"; parashaLoadComplete = true; Ui.requestUpdate(); return; }
        var candleMinutes = currentSettings.get("CandleMinutes");
        var candleParam = candleMinutes > 0 ? "&b=" + candleMinutes.toString() : "";
        var havdalahParam = currentSettings.get("HavdalahMode") == 1 ?
            "&m=" + currentSettings.get("HavdalahMinutes").toString() : "&M=on";
        var url = "https://www.hebcal.com/hebcal?v=1&cfg=json&maj=on&min=on&nx=on&mf=on&ss=on&mod=on&s=on&leyning=off&i=on&c=on" +
            loc + candleParam + havdalahParam + "&start=" + currentDateIso() + "&end=" + dateIsoOffset(14);
        requestCount++;
        var options = { :method => Comm.HTTP_REQUEST_METHOD_GET, :responseType => Comm.HTTP_RESPONSE_CONTENT_TYPE_JSON };
        Comm.makeWebRequest(url, null, options, method(:onReceive));
    }

    function finishLoad() {
        parashaLoadComplete = true;
        Ui.requestUpdate();
    }

    function onReceive(responseCode as Lang.Number, data as Lang.Dictionary or Lang.String or Null) as Void {
        // The watch has very little memory: an oversized response fails with -402 / -403.
        if (responseCode == -402) { statusText = "Calendar response too large"; finishLoad(); return; }
        if (responseCode == -403) { statusText = "Calendar memory limit"; finishLoad(); return; }
        // No phone or no network: keep going with the times already saved.
        if (responseCode != 200 || !(data instanceof Lang.Dictionary)) {
            if (!updateParashaForToday()) { currentParashaName = "No connection"; }
            statusText = "Using saved times";
            finishLoad(); return;
        }
        var items = (data as Lang.Dictionary).get("items");
        if (!(items instanceof Lang.Array) || (items as Lang.Array).size() == 0) {
            if (!updateParashaForToday()) { currentParashaName = "Unavailable"; }
            statusText = "Using saved times";
            finishLoad(); return;
        }
        var parashaByDate = {} as Lang.Dictionary<Lang.String, Lang.String>;
        var holidayByDate = {} as Lang.Dictionary<Lang.String, Lang.String>;
        var fetchedCandles = {} as Lang.Dictionary<Lang.String, Lang.String>;
        var fetchedHavdalah = {} as Lang.Dictionary<Lang.String, Lang.String>;
        var itemArr = items as Lang.Array<Lang.Object>;
        for (var i = 0; i < itemArr.size(); i++) {
            var item = itemArr[i];
            if (!(item instanceof Lang.Dictionary)) { continue; }
            var itemDict = item as Lang.Dictionary;
            var category = itemDict.get("category");
            var itemDate = itemDict.get("date");
            var hebrewTitle = itemDict.get("hebrew");
            if (category == null || itemDate == null) { continue; }
            var parsedDate = parseHebcalDate(itemDate.toString());
            if (parsedDate == null) { continue; }
            var dateIso = parsedDate.get("iso");
            if (category.equals("parashat") && hebrewTitle != null) { parashaByDate.put(dateIso, hebrewTitle.toString()); }
            else if (category.equals("holiday") && hebrewTitle != null) { holidayByDate.put(dateIso, hebrewTitle.toString()); }
            else if ((category.equals("candles") || category.equals("havdalah")) && parsedDate.get("hhmm") != null) {
                // Two candle times on one day (a holiday going into Shabbat): keep the earliest;
                // two Havdalah times: keep the latest.
                var hhmm = parsedDate.get("hhmm");
                var target = category.equals("candles") ? fetchedCandles : fetchedHavdalah;
                var previous = target.get(dateIso);
                if (previous == null || (category.equals("candles") && timeMinutes(hhmm) < timeMinutes(previous)) ||
                    (category.equals("havdalah") && timeMinutes(hhmm) > timeMinutes(previous))) { target.put(dateIso, hhmm); }
            }
        }
        // One display name per day: the holiday if there is one, else the coming week's parasha.
        var fetchedCalendar = {} as Lang.Dictionary<Lang.String, Lang.String>;
        for (var offset = 0; offset <= 14; offset++) {
            var dateIso = dateIsoOffset(offset);
            var dayName = holidayByDate.get(dateIso);
            if (dayName == null) {
                for (var parashaOffset = offset; parashaOffset <= 14; parashaOffset++) {
                    dayName = parashaByDate.get(dateIsoOffset(parashaOffset));
                    if (dayName != null) { break; }
                }
            }
            if (dayName != null) { fetchedCalendar.put(dateIso, dayName); }
        }
        if (fetchedCalendar.size() > 0 || fetchedCandles.size() > 0 || fetchedHavdalah.size() > 0) {
            var newMeta = {"fp" => settingsFingerprint(), "from" => currentDateIso(), "to" => dateIsoOffset(14)};
            calendarCache = fetchedCalendar.size() > 0 ? fetchedCalendar : calendarCache;
            zmCandles = fetchedCandles;
            zmHavdalah = fetchedHavdalah;
            zmMeta = newMeta;
            Storage.setValue("calendarCache", calendarCache);
            Storage.setValue("zmCandles", zmCandles);
            Storage.setValue("zmHavdalah", zmHavdalah);
            Storage.setValue("zmMeta", zmMeta);
            zmanimDirty = false;
            statusText = "";
        } else { statusText = "No times in response"; }
        if (!updateParashaForToday()) { currentParashaName = "No parasha found"; }
        recomputeNextEvent();
        finishLoad();
    }
}

// ---------- unit test ----------

(:test)
function testSettingsFingerprintChanges(logger) {
    var oldSettings = currentSettings;
    currentSettings = {"CityId" => 293397, "UseCustomLocation" => false,
        "CustomLat" => "", "CustomLon" => "", "CustomTzid" => "Asia/Jerusalem",
        "CandleMinutes" => 0, "HavdalahMode" => 0, "HavdalahMinutes" => 50};
    var first = settingsFingerprint();
    currentSettings.put("CandleMinutes", 40);
    Test.assertNotEqual(first, settingsFingerprint());
    currentSettings.put("CandleMinutes", 0);
    currentSettings.put("CityId", 281184);
    Test.assertNotEqual(first, settingsFingerprint());
    currentSettings.put("CityId", 293397);
    currentSettings.put("UseCustomLocation", true);
    Test.assertNotEqual(first, settingsFingerprint());
    currentSettings.put("CustomLat", "31.8");
    var customFingerprint = settingsFingerprint();
    currentSettings.put("CustomLat", "32.0");
    Test.assertNotEqual(customFingerprint, settingsFingerprint());
    currentSettings.put("CustomLon", "35.2");
    customFingerprint = settingsFingerprint();
    currentSettings.put("CustomLon", "35.3");
    Test.assertNotEqual(customFingerprint, settingsFingerprint());
    currentSettings.put("CustomTzid", "Asia/Jerusalem");
    customFingerprint = settingsFingerprint();
    currentSettings.put("CustomTzid", "Europe/London");
    Test.assertNotEqual(customFingerprint, settingsFingerprint());
    currentSettings.put("UseCustomLocation", false);
    currentSettings.put("HavdalahMode", 1);
    Test.assertNotEqual(first, settingsFingerprint());
    currentSettings.put("HavdalahMode", 0);
    currentSettings.put("HavdalahMinutes", 55);
    Test.assertNotEqual(first, settingsFingerprint());
    currentSettings = oldSettings;
    return true;
}
