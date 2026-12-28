using Toybox.Application;
using Toybox.Graphics;
using Toybox.WatchUi;

// "Download ahead", set per book: keep only its next N hours on the watch.
// Every sync drops the parts outside that window and fetches the ones missing
// from it. Hours are book time, whatever the playback speed.
//
// Such a book keeps its job for as long as it is on the watch: the job holds the
// file ids later parts need. It waits, with nothing to fetch, until the position
// moves on. Without a job (queue cleared, download refused) nothing is dropped.
module DownloadWindow {
    const MAX_HOURS = 75; // Chunks.MAX_TOTAL holds about 75 hours in all
    // Heard audio kept behind the position, so skipping back still works.
    const KEEP_SEC = 600;

    // { itemId => hours }, only books that have a window.
    function all() {
        var m = Application.Storage.getValue(Store.AHEAD_HOURS);
        return (m == null) ? {} : m;
    }

    // Hours to keep ahead, 0 = whole book.
    function hours(itemId) {
        var h = all()[itemId];
        return (h == null) ? 0 : h;
    }

    function setHours(itemId, h) {
        var m = all();
        if (h == 0) { m.remove(itemId); } else { m[itemId] = h; }
        Store.put(Store.AHEAD_HOURS, m);
    }

    function label(h) {
        return (h == 0) ? WatchUi.loadResource(Rez.Strings.wholeBook) : h.toString() + "h";
    }

    // A finished book that is queued again is a reread, from 0.
    function position(itemId) {
        var e = Progress.get(itemId);
        return ((e == null) || Progress.entryFinished(e)) ? 0 : e[0];
    }

    // First chunk of the window.
    function first(itemId, durs) {
        return Chunks.indexAt(durs, position(itemId) - KEEP_SEC);
    }

    // First chunk past what should be downloaded, for a listener at `positionSec`.
    function limitAt(itemId, durs, positionSec) {
        var h = hours(itemId);
        return (h == 0) ? Chunks.total(durs) : Chunks.indexAt(durs, positionSec + h * 3600);
    }
    function limit(itemId, durs) {
        return limitAt(itemId, durs, position(itemId));
    }

    // Most chunks the book will hold at once, when its download starts at `base`.
    function planned(itemId, durs, base) {
        return limit(itemId, durs) - ((hours(itemId) == 0) ? base : first(itemId, durs));
    }

    // Next chunk to fetch. A window fills its first gap from the position on,
    // so listening elsewhere, forwards or backwards, moves it.
    function next(itemId, job) {
        if ((hours(itemId) == 0) || Progress.isFinished(itemId)) { return job["done"]; }
        return BookStore.nextEmpty(itemId, Chunks.indexAt(job["durs"], position(itemId)));
    }

    // Chunks this job has to fetch now; 0 or less while it waits.
    function left(itemId, job) {
        return limit(itemId, job["durs"]) - next(itemId, job);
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
    function initialize(itemId) {
        Picker.initialize({
            :title => new WatchUi.Text({ :text => WatchUi.loadResource(Rez.Strings.downloadAhead),
                :color => Graphics.COLOR_LT_GRAY, :font => Graphics.FONT_XTINY,
                :locX => WatchUi.LAYOUT_HALIGN_CENTER, :locY => WatchUi.LAYOUT_VALIGN_BOTTOM }),
            :pattern => [new HoursFactory()],
            :defaults => [DownloadWindow.hours(itemId)]
        });
    }

    function onUpdate(dc) {
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_BLACK);
        dc.clear();
        Picker.onUpdate(dc);
    }
}

// Goes through the ordinary download path, also for a book already on the watch:
// that is what gives it the job its later parts need.
class DownloadAheadDelegate extends WatchUi.PickerDelegate {
    private var mDownload;
    private var mSpeed;

    function initialize(download, speed) {
        PickerDelegate.initialize();
        mDownload = download;
        mSpeed = speed;
    }

    function onAccept(values) {
        WatchUi.popView(WatchUi.SLIDE_RIGHT);
        mDownload.start(mSpeed, values[0]);
        return true;
    }

    function onCancel() {
        WatchUi.popView(WatchUi.SLIDE_RIGHT);
        return true;
    }
}
