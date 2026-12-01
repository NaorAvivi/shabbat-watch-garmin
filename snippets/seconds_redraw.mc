// Excerpt from ShabbatApp.mc (Garmin Connect IQ, Monkey C): the battery fix.
//
// First version: a timer fired every second and the whole screen was cleared and redrawn.
// On the first Shabbat that emptied about 30% of the battery in roughly 12 hours.
// Now: when only the seconds changed, the view clips to the small box around the seconds digits
// and repaints just that box. A full redraw happens once a minute (time, parasha, next times).
// Result: 8-10% of the battery for the whole of Shabbat.
//
// With seconds turned off in the settings, the timer is re-armed to wake once a minute,
// aligned to the start of the next minute.
// Lines unrelated to the redraw are left out ("..."). The rest of the source is private.

class MainView extends Ui.View {
    var _clockTimer;
    var _lastDisplayedMinute;
    var _secondsOnlyUpdate = false;   // true = the next onUpdate repaints only the seconds box
    var _showSeconds = true;
    var _minuteTimerPriming = false;
    var _layoutOk = false;            // the seconds box position is known after the first full draw
    var _yTime = 0;
    var _secX = 0;
    var _secW = 0;
    var _timeH = 0;
    // ...

    function onShow() {
        // ...
        _showSeconds = currentSettings.get("ShowSeconds");
        var clock = Sys.getClockTime();
        _lastDisplayedMinute = clock.hour * 60 + clock.min;
        _secondsOnlyUpdate = false;
        if (_showSeconds) {
            _clockTimer.start(method(:onClockTimer), TICK_MS, true);
        } else {
            // wake at the next whole minute, then every 60 s
            _minuteTimerPriming = true;
            _clockTimer.start(method(:onClockTimer), (60 - clock.sec) * 1000, false);
        }
        Ui.requestUpdate();
    }

    function onClockTimer() {
        if (!_showSeconds && _minuteTimerPriming) {
            _minuteTimerPriming = false;
            _clockTimer.start(method(:onClockTimer), 60000, true);
        }
        var clock = Sys.getClockTime();
        var minuteKey = clock.hour * 60 + clock.min;
        var minuteChanged = minuteKey != _lastDisplayedMinute || clock.sec == 0;
        if (minuteChanged) {
            // ... midnight rollover: switch to the next day's parasha from the cache
            _lastDisplayedMinute = minuteKey;
            recomputeNextEvent();
            _secondsOnlyUpdate = false;
        } else {
            _secondsOnlyUpdate = _showSeconds;
        }
        Ui.requestUpdate();
    }

    function drawSecondsOnly(dc) {
        var suffix = padTwo(Sys.getClockTime().sec);
        dc.setClip(_secX, _yTime, _secW, _timeH);
        dc.setColor(Gfx.COLOR_BLACK, Gfx.COLOR_BLACK);
        dc.fillRectangle(_secX, _yTime, _secW, _timeH);
        dc.setColor(Gfx.COLOR_WHITE, Gfx.COLOR_TRANSPARENT);
        dc.drawText(_secX + _secW / 2, _yTime, Gfx.FONT_NUMBER_MILD, suffix, Gfx.TEXT_JUSTIFY_CENTER);
        dc.clearClip();
    }

    function onUpdate(dc) {
        var width = dc.getWidth();
        if (_secondsOnlyUpdate && _layoutOk) {
            _secondsOnlyUpdate = false;
            drawSecondsOnly(dc);
            return;
        }
        // Full redraw: clear, date circle, title, battery, time, parasha, entry and exit times.
        dc.setColor(Gfx.COLOR_BLACK, Gfx.COLOR_BLACK); dc.clear();
        // ... layout: _yTime and _timeH are computed here from the font heights
        _layoutOk = true;
        var timeText = formatClockString(Sys.getClockTime(), _showSeconds);
        dc.setColor(Gfx.COLOR_WHITE, Gfx.COLOR_TRANSPARENT);
        dc.drawText(width / 2, _yTime, Gfx.FONT_NUMBER_MILD, timeText, Gfx.TEXT_JUSTIFY_CENTER);
        // remember where the two seconds digits are, for the next second's partial repaint
        var timeWidth = dc.getTextWidthInPixels(timeText, Gfx.FONT_NUMBER_MILD);
        var suffixWidth = dc.getTextWidthInPixels("00", Gfx.FONT_NUMBER_MILD);
        _secW = suffixWidth + 4;
        _secX = width / 2 + timeWidth / 2 - suffixWidth - 2;
        // ... parasha line, entry and exit times
    }
}
