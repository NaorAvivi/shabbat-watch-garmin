# Shabbat App for Garmin Instinct 2X

A Connect IQ watch app (Monkey C) that I built for myself and wear every Shabbat. It shows the time, the date, the weekly Torah portion or holiday, and when Shabbat or the holiday starts and ends, with no phone during Shabbat.

> **Code status:** the full source is private. This repository holds a write-up and [three excerpts](#code-excerpts) from the real app. Built with AI coding assistants; the problem, the experiments on the watch and the decisions were mine.

<p align="center"><img src="docs/screen.svg" alt="Illustration of the Shabbat screen" width="300"><br>
<sub>Illustration of the Shabbat screen. The dashed box is the only area repainted each second (see <a href="#2-the-battery-died-in-the-middle-of-shabbat">the battery fix</a>).</sub></p>

## The problem

I don't use my phone on Shabbat, but I still want to know the time and when Shabbat ends. A smartwatch can show that, but a normal watch app isn't suitable for Shabbat: the wrist heart-rate sensor, the raise-to-wake gesture and the step counter all keep running. Newer Garmin watches let you turn off step counting. Mine, the Instinct 2X, doesn't, and the Connect IQ SDK gives apps no way to turn it off either.

## How it went

### 1. The step counter: a limit of the SDK
The heart-rate sensor and the wake gesture can be switched off in the watch settings before Shabbat. Step tracking can't: the Instinct 2X has no setting for it, and the Connect IQ SDK offers no API that lets an app stop it. Left alone, the watch would count steps and log activity all through Shabbat.

This was the hardest part of the project. After a long stretch of research I built a **system-level workaround**: while the app runs, **the watch counts no steps and logs no activity**. I tested it on a weekday first and confirmed zero steps and nothing logged, and only then wore it on Shabbat. The method stays private.

### 2. The battery died in the middle of Shabbat
The first Shabbat version showed only "Shabbat Shalom" and the time with seconds. I went into Shabbat with about 30% battery, and the watch died roughly halfway through: **about 30% gone in 12 hours**, or more. Working through it with an AI assistant, I found the cause: the seconds changed every second, and every change redrew the **whole screen**.

The fix: when only the seconds change, the app repaints just the small box around the two seconds digits, and redraws the full screen once a minute. With seconds turned off, the app wakes only once a minute.

```mermaid
flowchart LR
    T([Every second]) --> Q{Did the<br>minute change?}
    Q -- no --> P[Repaint only<br>the seconds box]
    Q -- yes --> F[Full redraw: time,<br>portion, entry and exit]
```

**Result: 8-10% of the battery for the whole of Shabbat.** → [`snippets/seconds_redraw.mc`](snippets/seconds_redraw.mc)

### 3. Times and the Torah portion, without a phone
Once the clock was reliable I added the Torah portion and the entry and exit times. On Shabbat the phone is off, so the app gets everything in **one request** to the [Hebcal](https://www.hebcal.com) API, through the paired phone, on the start screen. It saves the next 15 days on the watch. Two weeks, not one, because a holiday next to Shabbat (Rosh Hashana, for example) can last several days without a phone. The saved data is reused while at least 7 days are left and the location settings haven't changed. → [`snippets/calendar_cache.mc`](snippets/calendar_cache.mc)

From the saved times, the app works out the current or next Shabbat or holiday window. This also has to work for a multi-day holiday and across the new year, and it has unit tests. → [`snippets/shabbat_window.mc`](snippets/shabbat_window.mc)

### 4. Safety details for a watch worn all day
- **Start screen:** a reminder to turn off heart rate and the wake gesture. If the heart-rate sensor is still on, the app shows a warning screen instead and won't continue.
- **Start:** pressing GPS starts Shabbat mode with a vibration.
- **No accidental exit:** every button is locked. To leave you hold GPS for 3 seconds, feel a vibration, then press back twice.
- **No GPS:** the location is a city chosen in the phone settings (or custom coordinates), so the app needs no location permission.

## How it works

```mermaid
flowchart LR
    A([Open the app]) --> B{Heart-rate<br>sensor on?}
    B -- yes --> W[Warning screen<br>GPS = check again]
    W --> B
    B -- no --> C{Saved calendar<br>still good?}
    C -- no --> H[One Hebcal request<br>via the phone, 15 days]
    H --> R
    C -- yes --> R[Start screen<br>ready]
    R -- press GPS --> M([Shabbat screen])
```

The cache is "still good" while the location and time settings are unchanged and at least 7 days are left. During Shabbat the app makes no requests at all.

## What's on the screen
- Battery percentage and "Shabbat Shalom"
- Day and date in the watch's small round sub-display
- Time in hours, minutes and (optionally) seconds
- The weekly Torah portion, or the holiday's name
- Entry and exit times of the current or next Shabbat or holiday

## Code excerpts
Excerpts from the real source, with unrelated lines marked `...`. They won't build on their own.

| File | What it shows |
|---|---|
| [`seconds_redraw.mc`](snippets/seconds_redraw.mc) | The battery fix: repaint only the seconds box, a full redraw once a minute |
| [`calendar_cache.mc`](snippets/calendar_cache.mc) | One Hebcal request, parsing on a low-memory device, offline fallback, cache check |
| [`shabbat_window.mc`](snippets/shabbat_window.mc) | Finding the Shabbat or holiday window, with unit tests |

## Stack
Monkey C · Garmin Connect IQ SDK (API 3.4) · Hebcal REST API · tested on a real Instinct 2X

## Credits
Zmanim and calendar data: [Hebcal.com](https://www.hebcal.com) (CC BY 4.0). Hebcal recommends asking a local rabbi about the accuracy of zmanim.

© Naor Avivi. Shared for reading; not licensed for reuse.
