using Toybox.Application;
using Toybox.Graphics;
using Toybox.WatchUi;

// "Download ahead": keep only the next N hours of each book on the watch. Every
// sync drops the parts already heard and fetches up to N hours past the
// listener's position. 0 = whole book.
//
// A book's job stays queued until its last part is downloaded. In between it
// waits, with nothing left to fetch, until the position moves on. Hours are
// book time, whatever the playback speed.
module DownloadWindow {
    const MAX_HOURS = 75; // Chunks.MAX_TOTAL holds about 75 hours in all
    // Heard audio kept behind the position, so skipping back still works.
    const KEEP_SEC = 600;

    function hours() {
        var h = Application.Storage.getValue(Store.AHEAD_HOURS);
        return (h == null) ? 0 : h;
    }

    // False, changing nothing, when more hours would let the queued books grow
    // past Chunks.MAX_TOTAL. Downloads.queue only checked them at the old hours.
    function setHours(h) {
        var old = hours();
        Store.put(Store.AHEAD_HOURS, h);
        var grows = (old != 0) && ((h == 0) || (h > old));
        if (grows && (Downloads.plannedChunks("") > Chunks.MAX_TOTAL)) {
            Store.put(Store.AHEAD_HOURS, old);
            return false;
        }
        return true;
    }

    function label(h) {
        return (h == 0) ? WatchUi.loadResource(Rez.Strings.wholeBook) : h.toString() + "h";
    }

    // A finished book on the watch is a reread, which starts from 0.
    function position(itemId) {
        var e = Progress.get(itemId);
        return ((e == null) || Progress.entryFinished(e)) ? 0 : e[0];
    }

    // First chunk to keep; everything before it has been heard.
    function first(itemId, durs) {
        return (hours() == 0) ? 0 : Chunks.indexAt(durs, position(itemId) - KEEP_SEC);
    }

    // First chunk NOT to download yet, for a listener at `positionSec`.
    function limitAt(durs, positionSec) {
        var h = hours();
        return (h == 0) ? Chunks.total(durs) : Chunks.indexAt(durs, positionSec + h * 3600);
    }
    function limit(itemId, durs) {
        return limitAt(durs, position(itemId));
    }

    // Chunks this job has to fetch now; 0 or less while it waits.
    function left(itemId, job) {
        var next = job["done"];
        var from = first(itemId, job["durs"]);
        if (next < from) { next = from; }
        return limit(itemId, job["durs"]) - next;
    }

    // Move a job past chunks that were heard elsewhere before being fetched.
    function advance(itemId) {
        var job = JobStore.get(itemId);
        if (job == null) { return; }
        var from = first(itemId, job["durs"]);
        if (from <= ((job["base"] != null) ? job["base"] : 0)) { return; }
        job["base"] = from;
        if (job["done"] < from) { job["done"] = from; }
        JobStore.put(itemId, job);
    }
}

// One wheel of hours: 0 (whole book) up to MAX_HOURS.
class HoursFactory extends WatchUi.PickerFactory {
    function initialize() {
        PickerFactory.initialize();
    }
    function getSize() { return DownloadWindow.MAX_HOURS + 1; }
    function getValue(index) { return index; }
    function getDrawable(index, selected) {
        return new WatchUi.Text({ :text => DownloadWindow.label(index),
            :color => Graphics.COLOR_WHITE, :font => Graphics.FONT_MEDIUM,
            :locX => WatchUi.LAYOUT_HALIGN_CENTER, :locY => WatchUi.LAYOUT_VALIGN_CENTER });
    }
}

class DownloadAheadPicker extends WatchUi.Picker {
    function initialize() {
        Picker.initialize({
            :title => new WatchUi.Text({ :text => WatchUi.loadResource(Rez.Strings.downloadAhead),
                :color => Graphics.COLOR_LT_GRAY, :font => Graphics.FONT_XTINY,
                :locX => WatchUi.LAYOUT_HALIGN_CENTER, :locY => WatchUi.LAYOUT_VALIGN_BOTTOM }),
            :pattern => [new HoursFactory()],
            :defaults => [DownloadWindow.hours()]
        });
    }

    function onUpdate(dc) {
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_BLACK);
        dc.clear();
        Picker.onUpdate(dc);
    }
}

class DownloadAheadDelegate extends WatchUi.PickerDelegate {
    function initialize() {
        PickerDelegate.initialize();
    }

    function onAccept(values) {
        WatchUi.popView(WatchUi.SLIDE_RIGHT);
        if (!DownloadWindow.setHours(values[0])) {
            WatchUi.pushView(new ErrorView(WatchUi.loadResource(Rez.Strings.downloadsFull)),
                new ErrorViewDelegate(), WatchUi.SLIDE_LEFT);
        }
        return true;
    }

    function onCancel() {
        WatchUi.popView(WatchUi.SLIDE_RIGHT);
        return true;
    }
}
