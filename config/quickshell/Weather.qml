pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// The weather outside, from Open-Meteo (open-meteo.com: free, no account). The place is the city typed in the
// settings or, without one, the main city of the time zone: the PC is never located. Asked for every 30 minutes.
Singleton {
    id: root

    readonly property var s: Settings.data
    readonly property bool on: s.showWeather
    property string zone: ""                    // Europe/Paris
    readonly property string wanted: s.weatherCity.trim() !== "" ? s.weatherCity.trim()
        : zone.includes("/") && !zone.startsWith("Etc/") ? zone.split("/").pop().replace(/_/g, " ") : ""
    readonly property string key: wanted + "|" + zone + "|" + I18n.lang

    property var place: null                    // { key, name, latitude, longitude }
    property var now: null                      // { temperature, feels, code, day, at }
    property var days: []                       // [{ date, code, low, high }]
    property bool unknown: false                // no such city
    property real clock: Date.now()
    readonly property bool ready: on && now !== null && clock - now.at < 3 * 3600 * 1000

    readonly property bool fahrenheit: s.weatherUnit === "f" || (s.weatherUnit === "auto" && Qt.locale().measurementSystem === Locale.ImperialUSSystem)
    function degrees(celsius: real): string { return Math.round(fahrenheit ? celsius * 9 / 5 + 32 : celsius) + "°"; }

    // The codes of the World Meteorological Organization, brought down to what the icon can draw
    function kind(code: int): string {
        return code <= 1 ? "clear" : code === 2 ? "partly" : code === 3 ? "cloudy" : code <= 48 ? "fog" : code <= 57 ? "drizzle"
            : code <= 67 ? "rain" : code <= 77 ? "snow" : code <= 82 ? "rain" : code <= 86 ? "snow" : "thunder";
    }
    function describe(code: int): string {
        return I18n.t(({ clear: "WEATHER_CLEAR", partly: "WEATHER_PARTLY", cloudy: "WEATHER_CLOUDY", fog: "WEATHER_FOG", drizzle: "WEATHER_DRIZZLE",
                         rain: "WEATHER_RAIN", snow: "WEATHER_SNOW", thunder: "WEATHER_THUNDER" })[kind(code)]);
    }

    function fetch(url: string, then: var): void {
        const asked = key, r = new XMLHttpRequest();
        r.onreadystatechange = () => {
            if (r.readyState !== XMLHttpRequest.DONE || asked !== root.key || !root.on) return;
            let answer = null;
            try { if (r.status === 200) answer = JSON.parse(r.responseText); } catch (e) {}
            if (answer) then(answer);
            else retry.restart();               // no network yet
        };
        r.open("GET", url);
        r.send();
    }
    function refresh(): void {
        clock = Date.now();
        if (!on || wanted === "") return;
        if (place?.key === key) { ask(); return; }
        const asked = key, city = wanted.split(",")[0].trim(), region = wanted.split(",").slice(1).join(",").trim().toLowerCase();
        fetch("https://geocoding-api.open-meteo.com/v1/search?count=10&format=json&language=" + I18n.lang + "&name=" + encodeURIComponent(city), found => {
            const all = found.results ?? [];
            // "Paris, Texas" is looked for in the region or country; a mere "Paris" is the one of this time zone, or the best known
            const it = region !== "" ? all.find(p => [p.country, p.country_code, p.admin1].some(n => (n ?? "").toLowerCase().includes(region)))
                : all.find(p => root.s.weatherCity.trim() === "" && p.timezone === root.zone) ?? all[0];
            root.unknown = !it;
            if (!it) { root.now = null; root.days = []; return; }
            root.place = { key: asked, name: it.name, latitude: it.latitude, longitude: it.longitude };
            root.ask();
        });
    }
    function ask(): void {
        fetch("https://api.open-meteo.com/v1/forecast?timezone=auto&forecast_days=6&current=temperature_2m,apparent_temperature,weather_code,is_day"
              + "&daily=weather_code,temperature_2m_max,temperature_2m_min&latitude=" + place.latitude.toFixed(2) + "&longitude=" + place.longitude.toFixed(2), w => {
            if (!w.current || !w.daily) return;
            root.now = { temperature: w.current.temperature_2m, feels: w.current.apparent_temperature, code: w.current.weather_code, day: w.current.is_day === 1, at: Date.now() };
            root.days = w.daily.time.map((d, i) => ({ date: d, code: w.daily.weather_code[i], low: w.daily.temperature_2m_min[i], high: w.daily.temperature_2m_max[i] }));
            root.clock = Date.now();
            file.setText(JSON.stringify({ place: root.place, now: root.now, days: root.days }));
        });
    }

    onKeyChanged: soon.restart()
    onOnChanged: soon.restart()
    Timer { id: soon; interval: 600; onTriggered: root.refresh() }
    Timer { id: retry; interval: 60000; onTriggered: root.refresh() }
    // Each minute, against the clock: a PC that slept asks again when it wakes up
    Timer {
        interval: 60000
        repeat: true
        running: root.on
        onTriggered: {
            root.clock = Date.now();
            if (root.now !== null && root.clock - root.now.at > 30 * 60000) root.refresh();
        }
    }

    Process {
        running: true
        command: ["readlink", "-f", "/etc/localtime"]
        stdout: StdioCollector { onStreamFinished: root.zone = text.trim().replace(/^.*\/zoneinfo\/(posix\/|right\/)?/, "") }
    }
    // The last answer, shown at once when the interface starts again
    FileView {
        id: file
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/simple-arch-weather.json"
        blockLoading: true
        printErrors: false
    }
    Component.onCompleted: {
        try {
            const old = JSON.parse(file.text());
            place = old.place; now = old.now; days = old.days;
        } catch (e) {}
        soon.restart();
    }
}
